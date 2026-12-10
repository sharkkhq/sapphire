# Defogger CPU-debugging engineering investigation

**Date:** 2026-11-30. **Target project:** Sapphire; pure-assembly debugger with Linux-hosted and bare-metal/remote backends. **Investigation scope:** CPU facilities only.

> **Status note (post-implementation):** This document is a pre-implementation engineering investigation preserved for its host measurements, architectural register/exception tables, and Linux UAPI reference details. Many items from §11 have since been implemented in `tools/defogger/`:
> - **Implemented:** Linux x86-64 ptrace core, INT3/TF stepping, full XSTATE (x87/SSE/AVX/AVX-512/PKRU), DR0–DR3 + AMD BPEXT perf range watchpoints (`tools/defogger/target/linux/`, `tools/defogger/main.asm`); GDB RSP client with `target.xml`, `qXfer:memory-map:read`, `QNonStop`, and `bs`/`bc` (`tools/defogger/target/rsp/`, [`../rsp.md`](../rsp.md)); counting PMCs, Zen 4 LbrExtV2, and IBS Op/Fetch with `swfilt=1` (`tools/defogger/capture/perf/`, [`../perf.md`](../perf.md)); QEMU TCG plugin + icount record/replay (`tools/defogger/adapters/qemu/`, `tools/defogger/replay/`, [`../record-replay.md`](../record-replay.md)); bare-metal serial KDP stubs for x86-64 (16/32/64-bit, COM1) and AArch64 (`virt` PL011) (`tools/defogger/stub/`, [`../kdp.md`](../kdp.md)); and native Zen 4 RCB record/replay (`tools/defogger/replay/native/`, [`../native-replay.md`](../native-replay.md)).
> - **Remains reference context (not implemented):** Native AArch64 Linux ptrace host backend (AArch64 is debugged via RSP/QEMU or KDP stub), Intel PT / PEBS / Architectural LBR, CoreSight ETM/ETE/TRBE / ARM SPE / BRBE decoders, `userfaultfd` checkpointing, seccomp-BPF syscall filtering, QMP machine-control client, and physical (non-QEMU) bare-metal bring-up.

## 0. Findings that change the implementation plan

1. **This host already supports useful unprivileged debugging and profiling at `perf_event_paranoid=2`.** Child-process ptrace, GP/FP/AVX-512 state, debug-register programming, instruction/block/syscall-emulation stepping, process memory access, user-only counters, 16-entry LBR samples, and IBS samples were exercised successfully.
2. **The rr clock is available.** AMD raw event `0xD1` counted exactly 1,000 / 10,000 / 1,000 conditional branches in isolated native loops; a separately monitored, ptraced child counted exactly 10,000. No policy changes or privileges were needed.
3. **Zen 4 LBR v2 is real and usable here, not just a marketing assumption:** CPUID, Linux's `amd_lbr_v2` flag, `cpu/caps/branches=16`, and actual 16-record perf samples agree. It is not Intel PT and does not provide complete execution history.
4. **IBS is usable here with software privilege filtering:** `exclude_kernel=1, config2=1` (`swfilt=1`) produced samples at paranoid 2. Without `swfilt`, both IBS PMUs rejected exclusion flags with `EINVAL`. Older blanket advice that IBS always requires root/paranoid -1 is wrong for this running kernel.
5. **Watchpoints exceed the usual x86 eight-byte limitation on this AMD host:** perf write-watch lengths 16 and 4,096 both worked and each counted one test store. These use AMD address-mask extensions while still consuming one of four debug-address slots.
6. **Important ABI pitfalls:** native raw ptrace PEEK uses an output pointer, unlike libc's word-returning wrapper; x86 perf instruction-breakpoint `bp_len` is **8 on this 64-bit kernel**, not 1; ptrace and RSP register orders differ; AArch64 BRK does not advance the saved PC like x86 INT3.
7. **Do not promise ordinary AArch64 hardware single-step at EL3.** AArch64 self-hosted debug exceptions target EL1 or EL2. EL3 needs cooperative BRK instrumentation, emulation/external debug, or QEMU gdbstub for comparable execution control.
8. **Build RSP interoperability early.** On this x86 host, tracing a `qemu-aarch64` host process with ptrace exposes x86 emulator state, not guest AArch64 registers. Use QEMU's RSP endpoint for the guest.

### Evidence and non-interference

No Sapphire source files were read or modified; no project builds, GPU-device/debugfs access, display access, module loads, policy changes, MSR writes, or VM launches were performed. The only persistent output is this report. Experiments used short-lived Python/ctypes drivers and anonymous executable mappings containing tiny x86 instruction sequences, plus their own forked children. Each invocation had a 25-second wall timeout; native loops were single-threaded and sub-millisecond. Downloads and PDF conversion were memory-to-memory. **No temporary directories or disk experiment artifacts were created, so none require deletion.**

`Observed` means tested on this machine; `architectural` means documented, not necessarily available on a target; `estimated` overheads are engineering budgets, not benchmark results. Online Linux `master` and current headers may describe newer interfaces than the running kernel; runtime failures below are intentional evidence of that distinction.

## 1. Host inventory and measured permission matrix

### 1.1 Machine

| Property | Observed value |
|---|---|
| OS/kernel | Arch/Omarchy, x86-64, `7.2.15-4-omarchy`, PREEMPT_DYNAMIC |
| CPU | Ryzen 9 7950X, AuthenticAMD, family `0x19`, model `0x61`, stepping 2; CPUID.1 EAX=`0x00A60F12` |
| Relevant CPU flags | `amd_lbr_v2`, `amd_lbr_pmc_freeze`, `perfmon_v2`, `ibs`, `bpext`, `xsave`, `xsaveopt`, `xsavec`, `xsaves`, `avx2`, AVX-512 families, `pku`, `ospke`, `user_shstk` |
| Credentials | UID 1000; effective/permitted capability masks both zero; experiment parent `Seccomp: 0` |
| Policies | `kernel.perf_event_paranoid=2`; `kernel.yama.ptrace_scope=1`; `vm.unprivileged_userfaultfd=0` |
| QEMU | System x86-64 and AArch64 installed, version 11.1.2; `qemu-aarch64` and GDB present |
| rr | Not installed/in PATH; no full rr record/replay run was performed |
| KVM | `/dev/kvm` readable and writable; no KVM VM was opened |
| Kernel facilities | PERF_EVENTS and AMD_BRS built in; AMD_UNCORE is a module, **not loaded** |
| RDPMC | Reading the `cpu/rdpmc` sysfs policy file was denied; a self perf mmap advertised `cap_user_rdpmc=1` (`capabilities=0x1E`) |

### 1.2 Complete PMU type snapshot

Numbers below are **this boot's dynamic PMU IDs**, not portable constants. Discover `type`, `format/*`, `caps/*`, and `events/*` at runtime.

| `/sys/bus/event_source/devices/NAME` | `type` |
|---|---:|
| software | 1 |
| cpu | 4 |
| breakpoint | 5 |
| kprobe | 8 |
| uprobe | 9 |
| ibs_fetch | 10 |
| ibs_op | 11 |
| amd_iommu_0 | 12 |
| msr | 13 |
| power | 14 |
| power_core | 15 |

There was **no** `amd_l3`, `amd_df`, `amd_umc_*`, `intel_pt`, or ARM PMU directory. Absence of uncore PMUs here does not mean absent hardware; no module was loaded to change the inventory. No IOMMU/GPU profiling was attempted.

### 1.3 Actual syscall probes

Perf tests used `perf_event_open` directly, 128-byte zero-initialized attrs, `pid=0` or our child TID, `cpu=-1`, `group_fd=-1`, `PERF_FLAG_FD_CLOEXEC=8`. Counting attrs used `disabled=1, exclude_kernel=1, exclude_hv=1`, unless noted. No long `perf record` workloads were run.

| Operation | Observed result / implication |
|---|---|
| `PTRACE_SEIZE`, `INTERRUPT` own child | Success; interrupt wait status `0x0080057F` = SIGTRAP / EVENT_STOP |
| `GETREGSET NT_PRSTATUS` | Success, 216 bytes |
| `GETREGSET NT_PRFPREG` | Success, 512 bytes |
| `GETREGSET NT_X86_XSTATE` | Success, **2,440 bytes**, standard rather than compacted (`XCOMP_BV=0`) |
| `GETREGSET NT_X86_XSAVE_LAYOUT=0x205` | `EINVAL`, although current installed headers define it; fallback to CPUID layout |
| `PTRACE_SINGLESTEP` | Success, wait `0x057F` |
| `PTRACE_SINGLEBLOCK=33` | Success; skipped two NOPs and stopped after a taken JMP, not after the first instruction; `si_code=TRAP_TRACE=2` |
| `PTRACE_SYSEMU=31` | Stopped on attempted `getpid`, `orig_rax=39`, RIP just after SYSCALL, RAX=`-ENOSYS`; no syscall executed |
| x86 debug regs through `PEEK/POKEUSER` | Success; DR0/DR7 programmed an execute breakpoint; trap at unchanged instruction PC, `si_code=4`, DR6=`0xFFFF0FF1` |
| `process_vm_readv` / `writev` child | Both transferred 8 bytes |
| `/proc/child/mem`, `/proc/child/maps` | Both readable; inherited scalar read correctly |
| Cycles/instructions/branches, user only | Success; counts nonzero, enabled time equaled running time |
| RCB raw `0xD1` and rr spelling `0x5100D1`, self | Both exactly 1,000 / 10,000 / 1,000 for three native loops |
| RCB, ptraced child, pinned event | Exactly **10,000**; `time_enabled=time_running=7,490 ns` in this short run |
| Cycles including kernel | `EACCES=13` |
| System-wide cycles, `pid=-1,cpu=allowed_cpu` | `EACCES=13` |
| User LBR sampling | Success: 10 sample records; each inspected sample had **16 branches** |
| perf self write watchpoint, 4/8-byte lengths | Opens succeeded; actual one-store test counted 1 |
| AMD perf write range, lengths 16 and 4,096 | Both succeeded; actual store at range offset 12 counted 1 |
| perf read-only watchpoint, x86 `bp_type=1` | `EINVAL=22` (read/write works; pure read unsupported) |
| perf x86 execute breakpoint `bp_len=1` / 8 | 1 rejected with `EINVAL`; 8 accepted |
| IBS fetch/op, exclude-kernel, no swfilt | Both `EINVAL=22` |
| IBS fetch/op, exclude-kernel, `config2=1` | Both opened and delivered actual user-IP samples |
| SpecLockMapCommit raw `0x825` / `0x510825` | Both opened; five isolated locked-add tests each returned **0** |
| `userfaultfd(O_CLOEXEC|O_NONBLOCK)` | `EPERM=1` |
| Same plus `UFFD_USER_MODE_ONLY=1` | Success despite `vm.unprivileged_userfaultfd=0` |
| `UFFDIO_API`, features initially 0 | API `0xAA`, returned features `0x1FFFF`; write-protect supported; **new read/write-protection feature absent** |

**Interpretation:** paranoid 2 forbids kernel/system-wide observation, not all raw hardware events. `PERF_TYPE_RAW` is not the same restriction as *raw tracepoints*. User-space, per-thread events are allowed subject to PMU/LSM/credential/resource constraints. Do not copy older rr wiki advice that paranoid must always be lowered to 1 without probing. [L3, L4, R1–R3]

### 1.4 Reproducible counter-test design

The measured native region contained no Python and no syscalls except the final disable:

```text
open disabled event: type=4, config=0xD1, read_format=3
ioctl(fd, 0x2403, 0)            ; RESET
ioctl(fd, 0x2400, 0)            ; ENABLE
mov ecx, N
again: dec ecx
       jnz again                ; exactly N retired conditional branches
mov eax, 16
mov esi, 0x2401                 ; PERF_EVENT_IOC_DISABLE
xor edx, edx                    ; fd remains in EDI
syscall
read(fd, {value, enabled_ns, running_ns}, 24)
```

For the child test: child requested `TRACEME`, then executed `INT3; MOV ECX,10000; DEC/JNZ loop; INT3`. Parent waited at first INT3, opened/enabled a pinned event on the child's TID, continued, waited at second INT3, disabled, and read exactly 10,000. This validates access and this loop's deterministic counting, **not** arbitrary workloads, PMU overflow skid, signal replay, or complete rr compatibility.

For LBR/IBS tests: period 100,000, one million native DEC/JNZ iterations, one metadata page plus eight data pages, count records in memory. LBR used `sample_type=IP|BRANCH_STACK=0x801`, `branch_sample_type=USER|ANY=9`. IBS used `sample_type=IP|RAW=0x401`, `exclude_kernel=1`, `config2=1`, no `exclude_hv/host/guest/idle`. Observed 10 records per test; IBS raw payload sizes were 36 bytes fetch and 68 bytes op. These are sample sizes on this host, not a forever-fixed decoding ABI.

## 2. Architectural availability by execution environment

| Target mode | A: Linux-hosted debugger | B: own bare metal / full-system QEMU |
|---|---|---|
| x86 real/16 | No native real-mode Linux process ABI on x86-64. Long mode has no VM86; use full-system QEMU/RSP. A 16-bit protected-mode LDT code segment is a separate, optional technique, **not real mode**. | IVT vectors 1/3, FLAGS.TF, 386+ DRs, INT3; segmented addressing, A20/wrap rules and 16-bit interrupt frames |
| x86 protected/32 | IA32-compat process if kernel enables it; ptrace GP/FP/xstate, TF, INT3, DRs. Linux owns ring 0; ptrace cannot single-step the kernel. | Own GDT/IDT, CPL transitions, paging optional, DR/MSR access at CPL0, 16- or 32-bit protected code segments |
| x86 long/64 | Main local backend; all tested facilities; CPUID/XGETBV and permitted perf access, not arbitrary CR/MSR reads | Own long-mode IDT/TSS/IST, page tables, CR/DR/MSR state; keep separate mode-transition handlers |
| AArch64 EL0 | Native AArch64 Linux ptrace or guest-side server: GP/FP/SVE/SME and HW debug regsets as supported. **This x86 host cannot natively ptrace guest ARM state.** | Debug exceptions handled at EL1/EL2; BRK, architectural step and comparators |
| AArch64 EL1 | Kernel is outside an ordinary Linux ptrace client's authority; kgdb/KVM/external/remote instrumentation is separate | Monitor at EL1 may debug own EL1 with KDE and debug-unmasked return state; EL2 can supervise lower ELs |
| AArch64 EL2 | Not a normal process target, even on VHE where Linux itself uses EL2 | Monitor at EL2 with proper MDCR routing can debug EL0/EL1 and appropriate EL2 execution; feature/authorization dependent |
| AArch64 EL3 | No process ptrace access to secure monitor/firmware | Can read/program lower-EL state if firmware permits; AArch64 ordinary hardware debug/step exceptions are not a general EL3 facility. Same-EL BRK exception instrumentation and QEMU/external halt debug remain useful |

All hosted facilities are per thread, not magically per process. Track TIDs, address-space sharing, fork/clone/vfork/exec, and breakpoint ownership independently. Guest architectural features and PMU timing are not established by host feature flags. QEMU TCG performance counters, where modeled, are not measurements of physical target microarchitecture. [I1, A1–A3, L1, Q1, Q2]

## 3. Execution control: x86

### 3.1 Single-step, software breakpoints, and conditional traps

| Mechanism | Encoding / control | Correct debugger behavior |
|---|---|---|
| Instruction step | FLAGS/EFLAGS/RFLAGS.TF, bit 8, mask `0x100`; #DB vector 1, DR6.BS bit 14 | Set in saved return frame; after a step save full state, identify all DR6 causes, clear/re-arm appropriately. Exception entry clears active TF; saved TF can remain set for repeated steps. |
| Resume flag | RF bit 16, `0x10000` | Suppresses an instruction-address debug fault for a resumed instruction, not a universal suppression of data/TF traps. Preserve kernel-managed semantics when using ptrace. |
| Software breakpoint | **`CC`**, one-byte INT3; #BP vector 3 | Save original byte, patch one byte at an actual instruction boundary, keep a patch/refcount table. Saved IP is just past INT3; for an owned breakpoint, rewind by 1. `CD 03` is a different two-byte INT encoding and not the normal patch. |
| Step over owned INT3 | Restore original; rewind; single-step one instruction; reinsert CC | Stop all sibling threads sharing executable memory before exposing the original byte; handle signals/fork/exec/faults during this dance. Never discard an application-owned CC or blindly rewind every SIGTRAP. |
| Branch/block step | `IA32_DEBUGCTL` / AMD DebugCtl MSR `0x1D9`, **BTF bit 1**, together with TF | Step on taken control transfers, not every fall-through basic block boundary. Linux `PTRACE_SINGLEBLOCK=33` handles privileged programming; verified on this Zen 4. |
| Syscall step | Linux `PTRACE_SYSCALL=24` | Stop at user/kernel boundary, not at every kernel instruction. Handle restart/signal/exec/seccomp states explicitly. |
| Syscall emulation | `PTRACE_SYSEMU=31`, `SYSEMU_SINGLESTEP=32` | Stop on entry without executing syscall; supply results/emulation. Not an automatic recording engine. Verified getpid skip on host. |
| Conditional trap | `Jcc` around INT3 / breakpoint condition evaluated by debugger | x86 DR conditions compare address/access type, **not arbitrary register/data expressions**. `INTO` (`CE`) traps on OF in legacy modes but is invalid in 64-bit mode; not a universal debug primitive. |

TF has special behavior around instructions that modify FLAGS, MOV/POP SS, REP string iterations, faults, interrupts and system calls; “one debugger step” is not always one entire high-level instruction or one iteration-free action. Use architectural rules and regression cases rather than assuming RIP simply advances once. Linux's step implementation specially handles POPF/IRET and syscall-return trapping. `PTRACE_SINGLEBLOCK` is x86-specific; **numeric request 33 means MTE tag access on AArch64**, not block step. [I1 §§20.2–20.4, D1 §§13.1.4–13.1.6, L7]

**Patching coherence:** x86 instruction/data caches are coherent, but a write is not a license to race another executing core or stale instruction stream. Use all-stop, complete stores, and a serializing/resume synchronization protocol for cross-modifying code. Do not use CLFLUSH as a substitute for synchronization. Hosted POKETEXT/proc-mem writes are preferable for read-only text; process_vm_writev normally respects write protection. Handle unaligned words/page edges with read-modify-write without overwriting adjacent patches.

### 3.2 DR0–DR7: shared four-slot resource

Architectural baseline, all modern x86 modes; address registers contain **linear/virtual addresses**, not physical addresses.

| Register/field | Meaning |
|---|---|
| DR0, DR1, DR2, DR3 | Four breakpoint addresses; execution and data points share these slots |
| DR4/DR5 | Not extra slots. Legacy aliases for DR6/DR7 when CR4.DE=0; invalid when debug extensions disallow them |
| DR6.B0–B3, bits 0–3 | Conditions sampled at last #DB. May include stale/non-enabled matches: intersect with enabled slots and consider every cause |
| DR6.BD bit 13 | General-detect/debug-register access event |
| DR6.BS bit 14 | Single-step cause |
| DR6.BT bit 15 | Task-switch trap, legacy hardware task switching; not a 64-bit task-switch mechanism |
| DR6.BLD bit 11 | **Active-low** bus-lock-detected status on CPUs that implement this feature |
| DR6 bit 16 | Intel RTM-related status where supported; AMD reserved/RA1 semantics differ—do not apply Intel feature bits unconditionally |
| DR7.Ln/Gn | Enables at bits `2n` / `2n+1`; local/global distinction relates to legacy task switches, not Linux process permission |
| DR7.RWn | Bits `16+4n .. 17+4n`: `00` execute; `01` write; `10` I/O if CR4.DE/platform supports; `11` data read/write |
| DR7.LENn | Bits `18+4n .. 19+4n`: `00` 1 byte; `01` 2; `11` 4; `10` 8 in supported 64-bit operation |
| DR7.GD bit 13 | General detect; raises #DB before MOV DR, sets BD; hardware clears GD on debug entry |
| DR7 bit 10 | Architecturally fixed 1; baseline disabled hardware value `0x400` |

Execution breakpoints match the instruction start before execution and require architectural LEN=00. Data watchpoints generally trap after the accessing instruction; report the access and post-instruction state, not a promise that memory was not modified. Ordinary data lengths require natural alignment. Split unaligned/cross-boundary ranges among slots or use a slower page-based mechanism. x86 has no pure-read comparator: use read/write and decode/filter if a read-only user request must be emulated.

DR6 is not automatically a fresh, zeroed event record. Save then clear relevant status while honoring reserved/fixed/active-low bits; Linux uses a baseline equivalent to `0xFFFF0FF0` on this machine. A blanket `MOV DR6,0` is poor portable code. Do not conflate #BP with DR6-based #DB. Disable or mask monitor-owned breakpoints on entry to avoid recursive debug traps.

### 3.3 AMD range/address-mask extension: valuable on this host

AMD APM §13.1.7 describes:

* CPUID `0x80000001:ECX[26]` indicates breakpoint address-mask support.
* ECX[30] extends masks across the debug-address registers and instruction/data ranges.
* MSRs: DR0 mask=`0xC0011027`; DR1=`0xC0011019`; DR2=`0xC001101A`; DR3=`0xC001101B`.
* Set mask bits exclude those address bits from comparison. First-generation limits differ by slot/access type; the additional extension removes those asymmetries. This host's ECX=`0x75C237FF` has both bits.
* Contemporary Linux perf accepts suitably aligned **power-of-two data lengths >8** on BPEXT CPUs, deriving `mask=bp_len-1`. Actual lengths 16 and 4,096 were verified here. Use perf rather than privileged MSR access.
* Linux's x86 perf parser does **not** expose instruction range breakpoints through this same `bp_len` path, even if bare hardware could do so. Ptrace's classic DR7 interface does not itself transport arbitrary mask MSRs.

Feature-probe, do not generalize this AMD result to Intel or all x86. Masked ranges still share the same four slots and may conflict with ptrace/perf users. [D1 §13.1.7; L8]

## 4. Execution control: AArch64

### 4.1 Step and BRK

| Mechanism | Required state / behavior |
|---|---|
| Software step | `MDSCR_EL1.SS` bit 0 **and** the architectural PSTATE.SS state machine. Return via `SPSR_ELx.SS` bit 21 set for active-not-pending; execution advances state, then a step exception becomes pending. Setting MDSCR.SS alone is insufficient. |
| Debug enables | `MDSCR_EL1.MDE` bit 15 enables breakpoint/watchpoint debug events; `KDE` bit 13 permits same-debug-target-EL events. For EL1/EL2 execution where applicable, return with `PSTATE.D=0` (DAIF.D is bit 9); debug handler keeps itself protected. Step has its own SS enable rather than simply being gated by MDE. |
| Routing | `MDCR_EL2.TDE` bit 8 routes debug exceptions to EL2 when enabled, otherwise appropriate events target EL1. MDCR_EL2/EL3 traps/disable controls, security state, VHE and debug authorization must also permit operation. |
| Software breakpoint | `BRK #imm16` = `0xD4200000 | (imm16 << 5)`; four-byte aligned, full instruction replacement. Immediate appears in ESR ISS low 16 bits. |
| Saved PC | ELR points **at BRK**, not PC+4. To execute the replaced instruction, restore and step at the same PC. To deliberately skip a literal BRK, explicitly advance by 4. |
| BRK enable semantics | BRK is a synchronous breakpoint-instruction exception; **not masked by PSTATE.D or disabled just by MDE/KDE**. Do not use hardware-debug enable rules to decide whether BRK can trap. |
| Condition | A64 BRK has no condition suffix. Use `B.cond`/CBZ/TBZ around BRK, or evaluate conditions at a breakpoint stop. |
| Branch step | No portable A64 equivalent of x86 BTF. Decode branches and use hardware/temp software points or ordinary step; handle indirect targets and exceptions. Trace facilities are not an execution-control substitute. |

Useful ESR_ELx EC values: hardware breakpoint lower/current EL=`0x30/0x31`; software step=`0x32/0x33`; watchpoint=`0x34/0x35`; AArch64 BRK=`0x3C`. Save ESR, ELR, SPSR, and FAR when valid. For watchpoints inspect WnR and validity/syndrome bits; don't assume FAR is always precise or names the exact watched byte. Exclusive sequences can be disturbed by stepping/exceptions and repeat rather than completing a successful store-exclusive. [A1–A4, L9]

### 4.2 Hardware breakpoint/watchpoint discovery and controls

**Baseline AArch64 debug architecture:** up to 16 BVR/BCR pairs and 16 WVR/WCR pairs; implementations expose fewer. Discover, don't assume “six breakpoints/four watchpoints.”

| Item | Architectural representation |
|---|---|
| Counts | `1 + ID_AA64DFR0_EL1.BRPs[15:12]`; `1 + WRPs[23:20]`; context-aware comparator count `1 + CTX_CMPs[31:28]`, after checking debug architecture version |
| Newer exception to 16 | FEAT_Debugv8p9 can expand resources to 64 via extended ID_AA64DFR1 counts and MDSELR banking/enables. Baseline Linux `user_hwdebug_state` transports 16 slots; do not infer ABI support for 64 from hardware capability. |
| Execute pair | `DBGBVR<n>_EL1` address + `DBGBCR<n>_EL1` control |
| BCR | E bit 0; PMC privilege bits 2:1; BAS bits 8:5; HMC bit 13; SSC bits 15:14; LBN bits 19:16; BT bits 23:20 |
| Data pair | `DBGWVR<n>_EL1` address + `DBGWCR<n>_EL1` control |
| WCR | E bit 0; PAC privilege bits 2:1; LSC bits 4:3 (`01` load, `10` store, `11` both); BAS bits 12:5; HMC bit 13; SSC bits 15:14; LBN bits 19:16; WT bit 20; MASK bits 28:24 |
| Baseline watch window | Eight-byte aligned address plus a nonzero contiguous BAS byte-selection mask. Split ranges crossing an eight-byte window unless a supported broader mask is used. Linux perf accepts representable contiguous 1–8-byte subranges subject to target/kernel validation. |
| Larger mask | WCR.MASK=0 means none; values 3..31 ignore that many low address bits, for aligned power-of-two regions through 2 GiB; 1/2 reserved. Follow BAS/alignment/implementation restrictions. |
| Execute mask | BCR.MASK[28:24] requires **FEAT_BWE**; it is not a baseline A64 feature. Do not confuse WCR mask availability with BCR masks. |
| A64 execute granularity | Four-byte instruction, aligned address; BCR.BAS normally `0b1111`. AArch32/Thumb byte selections are different target modes. |
| Privilege/security | PMC/PAC combined with HMC/SSC (and newer SSCE) selects eligible EL/security states. Linux's ordinary user API uses EL0 privilege encoding `2`, not arbitrary raw programming of every field. |

**Linked context conditions:** BCR.BT selects address matching (`0` unlinked, `1` linked), Context ID (`2/3`), VMID (`8/9`), combined VMID+Context ID (`A/B`), with additional VHE-related types. Only the implementation's context-aware comparators support context matches. A linked address comparator or WCR.WT=1 uses LBN to require a matching context comparator. This permits “this virtual address in this context/VM,” not “the loaded data equals X.” It is not generally exposed through Linux's simplified ptrace/perf control fields: the kernel translates/sanitizes rather than allowing unrestricted context-link/MSR programming. [A2, A4; L9]

On Linux, `NT_ARM_HW_BREAK/WATCH` returns:

```text
u32 dbg_info; u32 pad;           ; low 8 bits = available slot count
                               ; next 8 bits = debug architecture version
16 * { u64 addr; u32 ctrl; u32 pad; }
```

Use the count, not the array capacity; preserve reserved fields as zero. Linux's simplified ctrl packs `enabled | privilege<<1 | type<<3 | BAS<<5`; for EL0 execute use type=0, for loads/stores type=1/2. Disabled slots do not require fabricating a full architectural register set. Writes may fail with EINVAL/ENOSPC. Breakpoints and watchpoints have separate banks, unlike x86's unified four-address bank.

### 4.3 ARM patching and I-cache maintenance

**Bare metal / injected code:** stop other executing PEs; save the original 32-bit instruction; store a complete aligned BRK instruction; perform required D-to-I coherence for every affected cache line:

```text
DC CVAU, address                 ; each D-cache line to PoU, if needed
DSB ISH
IC IVAU, address                 ; each I-cache line, if needed
DSB ISH
ISB                             ; on the PE that will execute
```

Obtain line sizes and IDC/DIC optimization permissions from CTR_EL0; do not hardcode a cache-line size. Bare-metal shareability/MMU setup may require a stronger appropriate barrier domain. Other PEs require a synchronized invalidation/context-synchronization protocol; one local ISB does not flush remote instruction pipelines. Repeat the protocol when restoring original code.

**Native Linux ptrace:** the kernel's architecture-specific remote write/cache-maintenance path supplies required coherency for supported text-patching interfaces; use it, rather than assuming process_vm_writev plus a cache clear in the tracer's different address space is sufficient. Linux's A64 kernel patching implementation is a useful reference. Still stop all threads and prevent execute-vs-patch races. [A1 “Caches and self-modifying code”; L9, L10]

## 5. Linux interface specification for a pure-assembly implementation

### 5.1 Native x86-64 syscall ABI and numbers

Use `SYSCALL`: RAX=number; args RDI, RSI, RDX, **R10**, R8, R9; RAX=result; RCX/R11 clobbered. Results in unsigned interval `[-4095,-1]` are negative errno, not libc's `-1` plus thread-local errno. Syscall pointers/long/iovec elements are 64-bit.

**Numbers refer to the debugger's native x86-64 ABI, even when the traced program is 32-bit.** Target syscall decoding needs an independent ABI table (i386, x32, AArch64). Do not send this table from an AArch64-native debugger. [L5]

| Needed operation | x86-64 syscall numbers |
|---|---|
| Basic I/O | read=0; write=1; close=3; fstat=5; poll=7; lseek=8; ioctl=16; pread64=17; pwrite64=18; readv=19; writev=20 |
| Memory | mmap=9; mprotect=10; munmap=11; memfd_create=319 |
| Signal handling | rt_sigaction=13; rt_sigprocmask=14; rt_sigreturn=15; kill=62; sigaltstack=131; tkill=200; tgkill=234; rt_tgsigqueueinfo=297 |
| Process/thread lifecycle | getpid=39; clone=56; fork=57; vfork=58; execve=59; exit=60; wait4=61; gettid=186; exit_group=231; execveat=322; clone3=435 |
| Debug/memory/perf | **ptrace=101; waitid=247; perf_event_open=298; process_vm_readv=310; process_vm_writev=311; userfaultfd=323** |
| Files/proc discovery | fcntl=72; readlink=89; getdents64=217; openat=257; newfstatat=262; readlinkat=267 |
| Configuration/control | modify_ldt=154; prctl=157; arch_prctl=158; futex=202; sched_setaffinity=203; clock_gettime=228; seccomp=317 |
| Poll/event loop | epoll_wait=232; epoll_ctl=233; ppoll=271; signalfd4=289; eventfd2=290; epoll_create1=291 |
| PID lifetime handles | pidfd_send_signal=424; pidfd_open=434; pidfd_getfd=438 |
| RSP/QMP socket transport | socket=41; connect=42; sendto=44; recvfrom=45; bind=49; listen=50; setsockopt=54; getsockopt=55; accept4=288 |

Native AArch64 port landmarks: ptrace=117, waitid=95, **wait4=260**, perf_event_open=241, process_vm_readv/writev=270/271, seccomp=277, userfaultfd=282. Its syscall instruction is `SVC #0`, number X8, args X0–X5, result X0; fork-style creation uses clone=220 rather than dedicated native fork/vfork syscalls. These are not QEMU-RSP packet IDs.

### 5.2 Ptrace requests

All requests are per **TID**. Most register/memory-changing operations require a ptrace-stop. `SEIZE` does not stop; follow with `INTERRUPT` and a matching wait event before inspection. `SEIZE` options are passed in data immediately; attach/TRACEME can use SETOPTIONS after stopping.

| Request | Value | Notes |
|---|---:|---|
| TRACEME | 0 | Child elects parent tracer |
| PEEKTEXT / PEEKDATA / PEEKUSER | 1 / 2 / 3 | UAPI also names PEEKUSER `PEEKUSR` |
| POKETEXT / POKEDATA / POKEUSER | 4 / 5 / 6 | POKEUSER address is offset in arch-specific `struct user` |
| CONT / KILL / SINGLESTEP | 7 / 8 / 9 | KILL obsolete; use an explicit kill interface |
| x86 GETREGS / SETREGS | 12 / 13 | Prefer GETREGSET for extensibility |
| x86 GETFPREGS / SETFPREGS | 14 / 15 | Legacy FP/SSE subset, not full AVX-512 |
| ATTACH / DETACH | 16 / 17 | ATTACH injects SIGSTOP and has attach-stop races |
| x86 GETFPXREGS / SETFPXREGS | 18 / 19 | Primarily 32-bit legacy extended FP API |
| SYSCALL | 24 | Entry/exit tracing |
| x86 GET_THREAD_AREA / SET_THREAD_AREA | 25 / 26 | 32-bit TLS descriptors |
| x86 ARCH_PRCTL | 30 | Arch-specific ptrace interface, distinct from syscall 158 |
| SYSEMU / SYSEMU_SINGLESTEP | 31 / 32 | x86; also defined/implemented in contemporary arm64 kernels—probe older targets rather than assume |
| x86 SINGLEBLOCK | 33 | **AArch64 33/34 are PEEKMTETAGS/POKEMTETAGS** |
| SETOPTIONS | `0x4200` | Replaces option set |
| GETEVENTMSG | `0x4201` | Output unsigned-long event data, e.g. new TID or exec old TID |
| GETSIGINFO / SETSIGINFO | `0x4202/03` | Full siginfo_t; needed to classify/reinject stops |
| GETREGSET / SETREGSET | `0x4204/05` | addr=NT type, data=`{u64 base,u64 length}` iovec pointer; length updated |
| SEIZE / INTERRUPT / LISTEN | `0x4206/07/08` | LISTEN preserves seized group-stop semantics |
| PEEKSIGINFO | `0x4209` | Queue inspection, not dequeue |
| GETSIGMASK / SETSIGMASK | `0x420A/0B` | addr=mask byte size; data=mask pointer |
| SECCOMP_GET_FILTER / GET_METADATA | `0x420C/0D` | Additional privilege/configuration limits |
| GET_SYSCALL_INFO | `0x420E` | addr=buffer size, data=buffer pointer; return actual available size |
| GET_RSEQ_CONFIGURATION | `0x420F` | Important for replay/rseq handling |
| SET/GET_SYSCALL_USER_DISPATCH_CONFIG | `0x4210/11` | Newer kernel-specific extensions |
| SET_SYSCALL_INFO | `0x4212` | New in contemporary UAPI; detect support, not baseline requirement |

**Raw-assembly PEEK trap:** Linux's native raw syscall `ptrace(PEEK*,tid,addr,&word)` returns status and writes the word through **data**. The C library ptrace wrapper instead returns that word. Implementing the wrapper convention directly at the syscall boundary silently reads the wrong thing. A returned memory word of all ones is not automatically an errno. The experiment used `syscall(101,3,tid,offset,&word)` successfully.

For this host's 64-bit `struct user`, `u_debugreg[0]` starts at byte **848**; DRn offset=`848+8*n`. This is not a generic target-independent ABI, and it is not an offset inside NT_PRSTATUS. DR4/DR5 writes are not supported. Linux virtualizes these debug registers with perf/hw-breakpoint bookkeeping. [L1, L2, L6, L8]

### 5.3 Options and events

| Option | Value | Event (`status>>16`) |
|---|---:|---:|
| TRACESYSGOOD | `0x000001` | Syscall stop SIGTRAP\|0x80 |
| TRACEFORK | `0x000002` | 1 |
| TRACEVFORK | `0x000004` | 2 |
| TRACECLONE | `0x000008` | 3 |
| TRACEEXEC | `0x000010` | 4 |
| TRACEVFORKDONE | `0x000020` | 5 |
| TRACEEXIT | `0x000040` | 6 |
| TRACESECCOMP | `0x000080` | 7 |
| EXITKILL | `0x100000` | Kill tracees if tracer exits; suitable for owned launch, opt-in for attach |
| SUSPEND_SECCOMP | `0x200000` | Privileged, not a normal unprivileged-debugger feature |

`PTRACE_EVENT_STOP=128` has no corresponding TRACE option; it is used for seized interrupt/group stops. `GETEVENTMSG` supplies event-specific data. TRACEEXIT is an early stop, **not** the final reap; TRACEEXEC can change a thread's visible TID. Maintain a state machine, not a “toggle entry/exit after every trap” Boolean.

### 5.4 Stop decoding and signals

Use `wait4(-1,&status,__WALL,...)`, where `__WALL=0x40000000`, to collect traced threads/clones. Decode:

```text
status == 0xFFFF                    => continued
(status & 0xFF) == 0x7F             => stopped
  stop_signal = (status >> 8) & 255
  ptrace_event = status >> 16
  stop_signal == (5|0x80)           => syscall stop if TRACESYSGOOD
  event != 0                       => ptrace event, not ordinary SIGTRAP
(status & 0x7F) == 0                => exited, code=(status>>8)&255
otherwise (after stopped/continued) => killed by status&0x7F,
                                      core flag=status&0x80
```

`waitid` instead fills siginfo: `CLD_EXITED=1`, KILLED=2, DUMPED=3, TRAPPED=4, STOPPED=5, CONTINUED=6. For ptrace stops, `si_status` carries the stop signal with event encoding; **do not run waitpid's packed-status macros on the entire siginfo result**. x86-64 siginfo fields: signo@0, errno@4, code@8, union@16; child pid@16, uid@20, status@24. Waitid ID selectors P_ALL=0/P_PID=1/P_PGID=2/P_PIDFD=3. Options: WNOHANG=1, WSTOPPED/WUNTRACED=2, WEXITED=4, WCONTINUED=8, WNOWAIT=`0x01000000`.

For ordinary SIGTRAP stops inspect GETSIGINFO and owned breakpoint state: `TRAP_BRKPT=1`, TRACE=2, BRANCH=3, HWBKPT=4, UNK=5, PERF=6; SI_KERNEL=`0x80`. **Linux x86 INT3 commonly reports SI_KERNEL rather than TRAP_BRKPT.** Block stepping on this host reported TRACE, not BRANCH. A deliberate kill/tgkill SIGTRAP can have a nonpositive SI code and must not be swallowed as an internal trap.

Relevant standard Linux x86-64/AArch64 signals: INT=2, ILL=4, TRAP=5, BUS=7, FPE=8, KILL=9, SEGV=11, CHLD=17, CONT=18, STOP=19, IO=29, SYS=31. Reinjection is meaningful at a signal-delivery stop: pass 0 to suppress an owned debugger trap, or the original/selected signal to deliver it. Do not blindly inject SIGTRAP at event/syscall stops. PTRACE_INTERRUPT is a tracer stop, not an application signal. Distinguish job-control group stops (use LISTEN for seized tasks) from signal-delivery stops; preserve SIGCONT behavior.

Catch SIGCHLD with a minimal handler/self-pipe or signalfd; block signals correctly when using signalfd/ppoll, drain waits, handle EINTR and ECHILD. Maintain per-TID stop reasons and pending signals. An in-process SIGTRAP handler can inspect ucontext as a cooperative alternative but cannot inspect arbitrary other processes or make SIGKILL/SIGSTOP catchable. [L1, L2, L11]

### 5.5 Memory access and syscall filtering

| Interface | Semantics / implementation consequence |
|---|---|
| `process_vm_readv/writev` | Fast bulk copies using local/remote iovec arrays; `flags=0`. May partially transfer; stop at unmapped/inaccessible pages. PTRACE_MODE_ATTACH_REALCREDS check. Does not stop target or create an atomic cross-thread snapshot. writev is not a forced-write text-patching primitive. |
| PEEK/POKETEXT/DATA | Word-sized fallback and text-patch path; read-modify-write neighboring bytes. Slower per syscall but works with tracer-authorized read-only text through kernel mechanisms. |
| `/proc/pid/mem` | Open with appropriate permissions, pread/pwrite at virtual address; attach-style FSCREDS access check. Handle holes, short I/O, exec/address-space lifetime and COW. Success on our child is not authority over unrelated tasks. |
| `/proc/pid/maps` | Read maps with addresses, perms, offset, device/inode/path; READ_FSCREDS checks. Map changes race unless stopped; filenames can contain spaces/deleted annotations. Compute PIE/shared-object load bias from ELF PT_LOAD mapping offsets, not just first start address. |
| `mprotect` + SIGSEGV | Page-granular software watch fallback only in target's address space (cooperation/injection). False positives and rearm races; generally expensive per access. |
| Userfaultfd | Also registers the **calling address space**; external debugger needs cooperation/injection and fd transfer, not just a pid. Useful dirty-page checkpoints or large writes, not drop-in transparent arbitrary-process hardware watchpoints. |

Yama scope 1 normally permits a parent/ancestor tracing its own descendant; unrelated same-UID attach may need the target's `PR_SET_PTRACER` consent or CAP_SYS_PTRACE. Dumpability, setuid transitions, LSMs and namespaces still matter. `PR_SET_PTRACER=0x59616D61`; it does not replace credential checks.

**Seccomp-assisted tracing:** child opts into `prctl(PR_SET_NO_NEW_PRIVS=38,1)` and installs classic BPF using `seccomp(SECCOMP_SET_MODE_FILTER=1,flags,&prog)` or `prctl(PR_SET_SECCOMP=22,SECCOMP_MODE_FILTER=2,&prog)`. Filter only syscalls needing observation to `SECCOMP_RET_TRACE=0x7FF00000 | tag16`, others to ALLOW=`0x7FFF0000`. Set TRACESECCOMP and CONT normally; stop only selected calls, use GETEVENTMSG/GET_SYSCALL_INFO, then request SYSCALL if the exit result is needed. This avoids two ptrace round trips for every uninteresting call.

Other action constants: TRAP=`0x00030000` (SIGSYS, no syscall execution), ERRNO=`0x00050000`, USER_NOTIF=`0x7FC00000`, LOG=`0x7FFC0000`, KILL_PROCESS=`0x80000000`. `SECCOMP_FILTER_FLAG_TSYNC=1`, NEW_LISTENER=8; user notification provides syscall mediation, not arbitrary instruction stops or register snapshots. Unprivileged installing a filter is possible, but installing one in an already running uncooperative process is not a plain external syscall.

Always check `seccomp_data.arch`: AUDIT_ARCH_X86_64=`0xC000003E`, I386=`0x40000003`, AARCH64=`0xC00000B7`; separately account for x32 syscall bit `0x40000000`. Modern seccomp/ptrace ordering differs from pre-4.8 kernels; test the supported baseline. Filters/NNP are sticky behavioral changes to the target, so make this a separate opt-in launch mode. [L1, L12]

### 5.6 Userfaultfd exact baseline and newer-feature trap

At this kernel policy, create with `UFFD_USER_MODE_ONLY=1 | O_CLOEXEC=0x80000 | O_NONBLOCK=0x800`. Without USER_MODE_ONLY the experiment got EPERM. A user-mode-only UFFD cannot transparently handle kernel-origin accesses; such faults can cause SIGBUS.

| UAPI | Value / x86-64 ioctl encoding |
|---|---|
| UFFD_API | `0xAA` |
| UFFDIO_API | `0xC018AA3F`, struct `{u64 api,features,ioctls}` |
| UFFDIO_REGISTER | `0xC020AA00`, range start/len + mode + returned ioctls |
| REGISTER_MODE_MISSING / WP / MINOR | 1 / 2 / 4 |
| UFFDIO_WRITEPROTECT | `0xC018AA06`, range start/len + mode |
| WRITEPROTECT_MODE_WP / DONTWAKE | 1 / 2 |
| UFFD_EVENT_PAGEFAULT | `0x12` |
| PAGEFAULT_FLAG_WRITE / WP / MINOR | 1 / 2 / 4 |
| FEATURE_PAGEFAULT_FLAG_WP | `1<<0` |
| Newer FEATURE_RWP / RWP_ASYNC | `1<<17` / `1<<18` |
| Newer REGISTER_MODE_RWP | `1<<3` |

Initialize API, inspect supported features/ioctls, then register and protect. Normal synchronous WP reports the **first write after arming**, not every write; unprotect wakes the faulting thread, and rearming for every write needs careful stepping/coordination. Best fit is page-diff checkpoints. Exact address and faulting TID reporting are optional negotiated features; granularity remains pages.

Current upstream documentation/installed headers also describe **read/write protection (RWP)**, which can catch reads to present protected pages. It is wrong to assert userfaultfd can never catch reads on any modern kernel. However **this running kernel reports features `0x1FFFF`, so RWP is not available here**, despite the header definitions. RWP also requires cooperative address-space setup and rearm, and is not an every-load hardware watchpoint. No page-fault handling workload was run during this investigation. [L13]

### 5.7 Perf/hw_breakpoint programming ABI

Portable type constants: HARDWARE=0, SOFTWARE=1, TRACEPOINT=2, HW_CACHE=3, RAW=4, BREAKPOINT=5. Dynamic PMUs override type with sysfs-discovered values.

| `perf_event_attr` offset | Field |
|---:|---|
| 0 / 4 | u32 type / u32 size |
| 8 | u64 config |
| 16 | u64 sample_period (or freq if flag selected) |
| 24 / 32 | u64 sample_type / read_format |
| 40 | u64 flags bitfield |
| 48 / 52 | u32 wakeup_events / bp_type |
| 56 / 64 | u64 bp_addr/config1 / bp_len/config2 |
| 72 | u64 branch_sample_type |
| 80 / 88 / 92 | sample_regs_user / sample_stack_user(u32) / clockid(s32) |
| 96 / 104 | sample_regs_intr / aux_watermark(u32) |
| 112 / 120 | aux_sample_size(u32) / sig_data(u64), in the 128-byte version |

A 128-byte attr was tested. Zero the complete structure; adapt on E2BIG using kernel-returned size rather than sending garbage/new unsupported bits.

Relevant flag bit numbers: disabled=0, inherit=1, pinned=2, exclusive=3, exclude_user=4, exclude_kernel=5, exclude_hv=6, freq=10, enable_on_exec=12, precise_ip=15..16, exclude_host=19, exclude_guest=20, inherit_thread=35, remove_on_exec=36, sigtrap=37. Newer headers may append further fields/flags; do not assume a literal struct size is eternal.

Read-format bits: TOTAL_TIME_ENABLED=1, TOTAL_TIME_RUNNING=2, ID=4, GROUP=8, LOST=16. With format=3, read `{u64 value,enabled,running}`. Multiplexed statistical counts can be scaled by enabled/running; **do not scale an rr deterministic clock**—require pinned, continuously scheduled counting and fail on unavailable resources.

Breakpoint attrs: `type=5`, `bp_type`: R=1/W=2/RW=3/X=4; lengths are byte counts. x86 pure R is unsupported. **Current Linux x86 perf requires X length `sizeof(long)` (8 here), then internally uses architectural LEN=00**; raw DR7 execute length remains one-byte encoding. AArch64 execute points are four-byte instructions. Watchpoints use representable lengths/alignment; AMD extended data ranges are described above. Use `sample_period=1` and either ring sampling, async fd notification, or supported synchronous `sigtrap=1`/`sig_data` setup (`remove_on_exec` requirements apply) if stops rather than counts are wanted. Ptrace DR access already gives conventional SIGTRAP tracee stops. A perf fd by itself does not necessarily stop a different target thread.

Ioctls used: ENABLE=`0x2400`, DISABLE=`0x2401`, RESET=`0x2403`; PERIOD=`0x40082404` (pointer to u64); group flag=1. Use mmap metadata/data rings, not a syscall for each sample. `data_head`@1024, `data_tail`@1032, `data_offset`@1040, `data_size`@1048 in metadata page. Acquire/read ordering before consuming head, release ordering before publishing tail; handle wrapped records, LOST/throttle notifications, size errors and buffer overruns. `PERF_RECORD_SAMPLE=9`.

A self-event mmap advertised `cap_user_rdpmc=1`. For fast reads follow the mmap seqlock algorithm, index/offset/pmc_width rules and CPU migration rules; do not execute arbitrary RDPMC indices just because the instruction exists. Debugger access to an event fd for another thread does not automatically make RDPMC report that thread's counter while the debugger runs. [L3, L4, L8]

## 6. Register model and save/restore completeness

### 6.1 x86 architectural set, aliases, and privilege boundaries

| Set | Enumerated registers / notes |
|---|---|
| 16-bit GP | AX BX CX DX SI DI BP SP; IP; FLAGS. AL/AH etc are aliases, not separate storage. On 386+, 32-bit registers remain architecturally usable with prefixes in real/16-bit code. |
| 32-bit GP | EAX EBX ECX EDX ESI EDI EBP ESP; EIP; EFLAGS |
| 64-bit GP | RAX RBX RCX RDX RSI RDI RBP RSP R8 R9 R10 R11 R12 R13 R14 R15; RIP; RFLAGS. E-register writes zero the upper half, 8/16-bit writes do not. |
| Segmentation | CS DS ES SS FS GS selectors; descriptor base/limit/access and hidden descriptor caches when available. Real-mode base normally selector<<4; protected mode requires descriptor lookup. In long 64-bit code CS/DS/ES/SS bases are effectively zero while FS_BASE/GS_BASE matter. |
| Flags | CF0, PF2, AF4, ZF6, SF7, TF8, IF9, DF10, OF11, IOPL12:13, NT14, RF16, VM17, AC18, VIF19, VIP20, ID21; preserve fixed/reserved bits, reject inappropriate writes. |
| x87 | Eight 80-bit physical R0–R7, logical ST(0)–ST(7) mapped by TOP; FCW, FSW (including TOP), tag word, last opcode FOP, last instruction/data pointers and mode-dependent selectors |
| MMX | MM0–MM7 alias the x87 physical data storage; do not save as independent registers |
| SSE | XMM0–7 in 32-bit execution; XMM0–15 in 64-bit; MXCSR and supported MXCSR_MASK |
| AVX | YMM0–15 in 64-bit, low 128 aliases XMM; high halves in separate xstate component; 32-bit architectural visibility differs |
| AVX-512 | ZMM0–31 (64-bit mode), K0–K7 64-bit masks; low XMM/YMM aliases; upper ZMM halves and high 16 ZMMs in separate components. Zen 4 has these; do not infer Intel AMX or AVX512ER/PF from “AVX-512.” |
| Other user xstate | PKRU; feature-dependent CET user shadow-stack state, MPX/AMX/APX on other targets. Discover components instead of hardcoding only Zen4's set. |
| Control/system | CR0, CR2, CR3, CR4, CR8 (64-bit), GDTR/IDTR, LDTR/TR, XCR0, IA32_XSS, EFER and system-call/base MSRs; privileges vary. CR1/CR5–7 are not general usable registers. |
| Debug/perf | DR0–3, DR6/7; DebugCtl, LBR/MSRs, PMCs, IBS state. Kernel-owned under Linux. |

Linux exposes the **task's user register context**, not arbitrary live kernel CR3, CR2, IDT, full hidden segment caches, MSRs, or privileged debug control. CPUID and XGETBV are ordinarily readable in user mode when permitted/enabled; writing XCR0/control/debug/MSRs is privileged. FSGSBASE availability allows user FS/GS-base operations, not unrestricted MSRs. `/dev/cpu/N/msr` is a separate privileged interface, not a debugger requirement.

Bare-metal saves must include whatever the stub clobbers, with per-CPU storage and proper xstate alignment/enables. Prefer an integer-only exception entry until extended state is safely saved. For true rewind/checkpoint restore, “all GP registers” is insufficient: memory, address-space/control context, interrupt/device state, and execution mode matter too. [I1 Vol.1 Chs.3,8–13; D1 Chs.2–3,13]

### 6.2 Linux x86 register order and FP layouts

Native x86-64 NT_PRSTATUS / `user_regs_struct` is **27 u64**, in order:

```text
 0 r15   1 r14   2 r13   3 r12   4 rbp   5 rbx
 6 r11   7 r10   8 r9    9 r8   10 rax  11 rcx
12 rdx  13 rsi  14 rdi  15 orig_rax
16 rip  17 cs   18 eflags 19 rsp 20 ss
21 fs_base 22 gs_base 23 ds 24 es 25 fs 26 gs
```

Offsets = index*8; 216 bytes. `orig_rax` is syscall bookkeeping, not a seventeenth general register. `struct pt_regs`' core frame stops earlier and is **not** identical to the full 216-byte user_regs_struct. A core-file NT_PRSTATUS note additionally wraps the register array in elf_prstatus; GETREGSET returns the array alone.

Compat i386 user GP regset is 17 u32, order `ebx ecx edx esi edi ebp eax ds es fs gs orig_eax eip cs eflags esp ss` (68 bytes); use returned regset size and target ABI, not native array indices.

64-bit NT_PRFPREG is a 512-byte FXSAVE-shaped image: FCW@0 u16, FSW@2 u16, abridged FTW@4, FOP@6 u16, FIP@8 u64, FDP@16 u64, MXCSR@24 u32, MXCSR_MASK@28 u32, 8×16-byte x87 slots@32, 16×16-byte XMM slots@160; remaining software/reserved area. Only 80 bits per x87 slot are payload. Abridged FTW is not the old full two-bit tag word; reconstruct classification if presenting the legacy view. For 32-bit FP ABI, don't reinterpret its legacy selectors/layout as this 64-bit structure.

### 6.3 XSAVE discovery and the exact host layout

`CPUID(0xD,0)` reports supported XCR0 bits in EDX:EAX and standard-layout size; XGETBV(0) reports enabled XCR0. `CPUID(0xD,1)` reports XSAVEOPT/C/GETBV1/S features and supervisor-state support. For each enabled/supported component `i>=2`, subleaf i: EAX=size, EBX=**standard** offset, ECX bit0=supervisor/IA32_XSS state, bit1=64-byte alignment requirement in compacted layout.

Host: supported/enabled XCR0=`0x2E7` (bits **0,1,2,5,6,7,9**); CPUID.D.0 EBX/ECX=`0x988` = 2,440 bytes. CPUID.D.1 EAX=`0xF`. XSAVE/XRSTOR buffers require 64-byte alignment.

| Component | State | Host standard offset | Size |
|---:|---|---:|---:|
| 0 | x87 | Legacy area, starts 0 | In 512-byte legacy region |
| 1 | SSE XMM/MXCSR | Legacy XMM@160 | Same legacy region |
| — | XSAVE header | 512 | 64 |
| 2 | YMM0–15 upper 128 | 576 | 256 |
| 5 | K0–K7 | 832 | 64 |
| 6 | ZMM0–15 upper 256 | 896 | 512 |
| 7 | ZMM16–31 full 512 | 1,408 | 1,024 |
| 9 | PKRU | 2,432 | 8 |
| 11 | CET user state, supervisor-managed xstate | EBX=0, **not standard user offset** | 16 |
| 12 | CET supervisor state | EBX=0, **not standard user offset** | 24 |

The last two are advertised supervisor components, not XCR0 bits here and not payloads to fetch from “offset zero.” Access relevant user shadow-stack metadata through supported kernel regsets (`NT_X86_SHSTK=0x204`), not by treating IA32_XSS state as normal user XSAVE.

Header `XSTATE_BV`@512 says which components have noninitial state; a clear bit implies architectural initial state, **not permission to display stale saved-buffer bytes as live registers**. `XCOMP_BV`@520 bit63 distinguishes compacted layout; low component bits specify included compacted state. Compacted offsets require accumulation/alignment rules and cannot use CPUID.EBX blindly. Kernel GETREGSET xstate here returned standard layout with `XCOMP_BV=0`; sample child's `XSTATE_BV=0x2A2`.

Preserve unknown components/reserved bytes appropriately when writing; don't zero unmodified registers, MXCSR reserved bits, or extended components accidentally. Restoring xstate with bits unsupported by the target/enables can fault. ptrace SETREGSET is validated by the kernel; bare metal must validate itself. New header `NT_X86_XSAVE_LAYOUT=0x205` could make discovery target-driven, but **running host rejected it**. For remote targets, get layout/capabilities from the remote endpoint, not local CPUID. [I1 Vol.1 Ch.13; L6, L14]

### 6.4 AArch64 complete debugger-facing register families

| Set | Registers / representation |
|---|---|
| GP | X0–X30 u64; W0–W30 low aliases with zero-extension on writes; X29 conventionally FP, X30 LR; XZR/WZR architectural constant, not stored; encoding 31 sometimes means SP rather than ZR |
| Stack/PC/status | SP, PC, PSTATE; privileged banked SP_EL0/1/2/3, ELR_EL1/2/3, SPSR_EL1/2/3. Normal user regset exposes current task SP/PC/PSTATE, not all banks. |
| Flags | NZCV bits 31..28, DAIF bits 9..6, SS21, IL20, EL/mode/SP selection bits; PAN/UAO/DIT/SSBS/TCO/BTYPE and other feature-dependent state. Do not make privileged bits user-writable just because a packet carries 64 bits. |
| FP/SIMD | V0–V31, 128-bit; Q/D/S/H/B are views/aliases. FPSR and FPCR each 32-bit. |
| TLS | TPIDR_EL0, TPIDRRO_EL0 as applicable; TPIDR2_EL0 for SME; transported through feature-dependent TLS ABI rather than fabricated GP slots |
| SVE | Z0–Z31, VL=16..256 **bytes** in 16-byte increments; P0–P15 each VL/8 bytes; FFR same predicate size; low 128 bits of Zn alias Vn; FPSR/FPCR and vector-length metadata |
| SME | Streaming SVE with independent SVL; SVCR.SM/ZA execution state, ZA matrix SVL×SVL **bytes**, TPIDR2_EL0; SME2 ZT0 is 64 bytes when supported. Active/lazy state and streaming/nonstreaming sets must be represented separately. |
| Address/control | SCTLR_ELx, TCR_ELx, TTBR0/1_ELx, MAIR_ELx, VBAR_ELx, ESR/FAR/ELR/SPSR, CONTEXTIDR, VTTBR/VTCR/HCR_EL2, SCR/MDCR_EL3; visibility constrained by EL/security state |
| Debug | MDSCR_EL1, MDCCINT_EL1, OSLAR/OSLSR, OS debug state, BVR/BCR/WVR/WCR banks, debug identification/authentication registers |
| Perf/trace | PMCR/PMCCNTR/PMEVCNTR/PMEVTYPER and enable/overflow/interrupt controls, SPE PMS/PMB regs, ETM/ETE/TRBE and BRBE registers as present |
| Other optional user state | PAC masks/keys, tagged-address/MTE control/tags, GCS, FPMR, POE, future extension state; discover and preserve, do not pretend all are universally accessible |

NT_PRSTATUS is `{u64 regs[31],sp,pc,pstate}` = **272 bytes**. NT_PRFPREG is `{u128 vregs[32]; u32 fpsr,fpcr,reserved[2];}` = **528 bytes**.

SVE/SSVE header is 16 bytes: `{u32 size,max_size; u16 vl,max_vl,flags,reserved}`. Fetch header first, allocate indicated size and retry. Flags bit0 distinguishes full SVE payload from FPSIMD-only where applicable. Full payload begins at aligned offset 16: 32 Zs, 16 predicates, FFR, then alignment to 16 before FPSR/FPCR. Use exact UAPI macros translated to assembly; scalable layout is endianness-invariant and differs from big-endian FPSIMD representation. ZA has a similar header and may contain no matrix payload when inactive; do not silently initialize or activate it while merely inspecting.

Linux syscalls preserve the low FPSIMD subset but may zero upper SVE/predicate/FFR state and exit streaming mode according to ABI; signal delivery/return has its own state records. SSVE FFR availability depends on SME_FA64. Prefer the kernel regsets over injecting MRS/SIMD instructions, which would alter target state and may trap. [L15–L17]

### 6.5 Regset note constants

| NT name | Value |
|---|---:|
| PRSTATUS / PRFPREG | 1 / 2 |
| X86_XSTATE / X86_SHSTK / X86_XSAVE_LAYOUT | `0x202 / 0x204 / 0x205` |
| ARM_VFP (AArch32 compatibility, not A64 FPSIMD) | `0x400` |
| ARM_TLS / HW_BREAK / HW_WATCH / SYSTEM_CALL | `0x401 / 0x402 / 0x403 / 0x404` |
| ARM_SVE / PAC_MASK / PACA_KEYS / PACG_KEYS | `0x405 / 0x406 / 0x407 / 0x408` |
| ARM_TAGGED_ADDR_CTRL / PAC_ENABLED_KEYS | `0x409 / 0x40A` |
| ARM_SSVE / ZA / ZT | `0x40B / 0x40C / 0x40D` |
| ARM_FPMR / POE / GCS | `0x40E / 0x40F / 0x410` |

Numbers alone do not guarantee a target kernel implements a regset or permits reading/writing keys/state. Probe stopped tracees, accept meaningful EINVAL/EIO/ENODEV failures, and describe absent vs inaccessible vs inactive separately. [L6, L15–L17]

## 7. Tracing and performance analysis

### 7.1 AMD Zen 4: exact host discovery

CPUID `0x80000022`: EAX=`0x00000007`, EBX=`0x00084106`, ECX=`0x00000003`, EDX=0.

* EAX bits 0/1/2 advertise PerfMonV2, LbrExtV2, LBR/PMC freeze.
* EBX[3:0]=**6 core PMCs**; [9:4]=**16 LBR entries**; [15:10]=**16 DF PMCs**; [21:16]=**8 total UMC PMCs**.
* ECX active-UMC mask=3, i.e. two active UMCs. Linux's current uncore driver divides the total UMC counter count across active UMCs (four each here), rather than treating EBX's 8 as eight per controller.
* Linux sysfs says `cpu/caps/branches=16`, `max_precise=0`; both IBS PMUs expose `caps/zen4_ibs_extensions=1`.
* Core raw format: event bits `config:0–7,32–35`; umask `8–15`; edge bit18; inv bit23; cmask bits24–31.

| Host alias / event | Encoding | Meaning / limitation |
|---|---|---|
| cpu-cycles | event `0x76` | Actual nonhalted cycles, not constant wall time |
| instructions | `0xC0` | Retired instructions; do not assume adequate determinism for replay |
| branch-instructions | `0xC2` | Retired branches broadly, **not specifically RCB** |
| branch-misses | `0xC3` | Aggregate mispredictions |
| rr RCB | `0xD1`, umask0 | Retired conditional branches; measured exact loops |
| cache-references | event `0x60`, umask `0xFF` | Kernel generic mapping, not a universal “all cache references” semantic |
| cache-misses | event `0x64`, umask `0x09` | Specific model event mapping; correlate with IBS for instruction attribution |
| ref-cycles | event `0x120`, umask `0x01` | Extended event; encode high event bits through documented sysfs format |
| stalled-cycles-frontend | event `0xA9` | Model-specific aggregate stall proxy, not a full pipeline timeline |

Generic perf config values: cycles=0, instructions=1, cache_references=2, cache_misses=3, branches=4, branch_misses=5, bus_cycles=6, stalled_frontend=7, stalled_backend=8, ref_cycles=9. Not every generic event is supported/equivalent on every CPU.

### 7.2 What each AMD facility actually gives

| Facility | Data / depth | Attribution and overhead |
|---|---|---|
| Core PMCs | Six programmable counters, typically 48-bit counters exposed/extended by perf; event counts and overflow samples | Cheap continuous counting; ordinary overflow sample IP skids. IPC/cache/stall ratios are aggregate, not proof a sampled instruction caused every counted event. Counter contention/multiplexing distorts short intervals. |
| L3 PMCs | Typically six shared L3 counters per complex on this family; model-specific core/thread/slice filters | Shared cache activity, misses and latency-type aggregates; not an exact per-process instruction trace. **No amd_l3 PMU exposed on this boot.** |
| DF PMCs | Hardware advertises 16; shared fabric/interconnect events | Traffic/bandwidth/connectivity pressure, no ordinary task attribution. Would require loaded driver and system-wide authorization; unavailable here as configured. |
| UMC PMCs | Advertised total 8 over 2 active UMCs | Memory-controller command/bandwidth/traffic aggregates, not instruction-address miss origins. Same exposure/authorization limitation. |
| IBS fetch | Tagged fetch address, fetch latency/completion, I-cache/TLB/page attributes and optional physical info | Statistical fetch-path latency/cache/TLB attribution; precise captured fetch address, not every fetched/retired instruction. NMI/sample overhead and sampling bias. |
| IBS op | Tagged operation RIP; tag-to-retire, completion-to-retire and applicable load-miss latency; load/store VA, data source, DC/TLB miss and branch flags/target as supported | Stronger load latency/cache-miss attribution than a skidding core overflow sample. It samples operations, sometimes speculative/multi-op subtleties—not a complete retired instruction ledger or all pipeline stall causes. |
| LBR v2 | **16 most recent recorded taken branches**, from/to, misprediction/speculation/validity metadata; branch-type/privilege filters | Cheap hardware history, context switched/filtered by kernel. Sampling adds interrupts and register-copy overhead. No memory values and no complete run history. This AMD Linux path does **not** provide Intel-style per-entry cycle latency values. |
| BRS | Earlier Family 19h/Zen 3 16-entry branch-sampling mechanism, fills a finite buffer after counter-triggered sampling | Not synonymous with LBR v2. Kernel limits trigger event/filters/frequency; effective period includes buffer filling and skid. Host has LBR v2, no BRS cpu flag; use detected LBR path. |

Bare-metal AMD PMCs: core select/count pairs start `0xC0010200/201`, stride 2 for six counters; L3 `0xC0010230/231`; DF `0xC0010240/241`; UMC base `0xC0010800` in the current kernel definitions. Do **not** program these on a Linux host or assume Genoa-specific uncore events are valid on Raphael. IBS MSRs include fetch `0xC0011030–32`, op `0xC0011033–39`, branch target `0xC001103B`; feature discovery determines extensions.

AMD LBR v2 select=`0xC000010E`, debug-extension configuration=`0xC000010F`; from/to pairs `0xC0010300+2*i` / `0xC0010301+2*i`, i=0..15 here. Kernel source handles sign extension, fused-branch address adjustment, validity/speculation flags and erratum 1452 filtering. Do not raw-copy undocumented bits into a user-facing “exact branch” record.

**IBS access details on this host:** fetch `rand_en=config:57`, `l3missonly=config:59`, `swfilt=config2:0`; op `cnt_ctl=config:19`, `l3missonly=config:16`, `swfilt=config2:0`. Period 100,000 is a multiple of 16. The kernel supports software exclusion filtering here, but the hardware still observes activity before filtering; kernel-only intervals can generate discarded samples and interrupt overhead. Do not set unsupported exclude_host/guest/idle (current IBS driver rejects these), or assume exclude_hv behaves identically to core PMCs.

`cpu/caps/max_precise=0` describes ordinary core PMCs, not absence of IBS. Linux may forward supported precise cycles/raw requests to IBS; selecting the actual IBS PMU is clearer. LBR cannot simply be added to an IBS sample: current IBS driver rejects branch-stack requests. [D1 §§13.1.8,13.2,13.3; D2–D3; L18–L21; R2]

### 7.3 Intel target support, not present on this AMD host

| Facility | Contents / limitations |
|---|---|
| Architectural/model PMCs | Discover count/width via CPUID.0xA and model event tables; PEBS can improve sampled-IP/data/latency attribution on supported events. AMD IBS is not programmed using PEBS MSRs. |
| Legacy LBR | Model-specific depths commonly 4/8/16/32, from/to and optional prediction/transaction/cycle info; not a fixed universal 32-entry stack |
| Architectural LBR | Discover support CPUID.7.0.EDX[19] and leaf `0x1C`, depth/capabilities and IA32_LBR_DEPTH; hardware-reported, not compile-time depth. Optional call-stack mode and XSAVES state. |
| BTS / Debug Store | Branch from/to records written to a memory buffer, legacy format and platform limits; potentially high bandwidth/overhead, privilege-sensitive. Not equal to a free unlimited LBR. |
| Intel PT | Compressed control-flow packets: conditional outcomes, indirect targets, mode/context/timing synchronization, optional timing/power/PTWRITE information. Decode against **exact executed code bytes**, including JIT/self-modification history. |

Intel PT is best for reconstructing control flow within a captured lossless interval, not reconstructing memory values or old register contents. It does not by itself implement reverse state execution or precise attribution of every pipeline stall. Trace bandwidth can reach hundreds of MB/s per core; decode can cost orders of magnitude more CPU time than recording. AUX-buffer management, overflow/loss, code-image retention and decoder complexity dominate a pure-asm implementation. Plan a plugin/file-import boundary instead of implementing a complete PT decoder first. This host has no Intel PT PMU. [I1 Vol.3 Chs.20–22,36; L22]

### 7.4 AArch64 target support

| Facility | Discovery / output | What it cannot promise |
|---|---|---|
| PMUv3 | ID_AA64DFR0 PMU version, PMCR.N, PMCEID event bitmaps; programmable counters plus cycle counter, EL filters/overflow sampling | Counters are implementation/version dependent (32/64-bit widths); skidding samples/aggregate event ratios do not form a pipeline timeline |
| SPE | FEAT_SPE; PMSIDR capability/min interval; perf `arm_spe_*` PMU and AUX packets: sampled op PC, timing, load/store address, cache/TLB/data-source/branch events | Statistical operation attribution; samples may collide/drop or be speculative, no full call graph/control-flow trace; data-source/latency details are implementation dependent |
| ETMv4 / ETE | Compressed instruction-path trace, context/exception information and optional timing; CoreSight source/link/sink plumbing or supported integrated transport | Not a complete data/register trace. Requires exact code and decoder (e.g. OpenCSD); availability/authorization/firmware routing varies |
| TRBE | Trace Buffer Extension: in-memory sink for ETE trace via TRB registers | A **sink**, not a substitute trace source or branch-history feature |
| BRBE | BRBIDR0 reports **8/16/32/64** record depth; BRBSRC/BRBTGT/BRBINF, branch types, exception level, prediction/speculation and optional cycle counts | Finite recent-history buffer, not continuous ETM-like execution trace or data history. Linux perf branch-stack support depends on kernel/CPU driver. |

Linux AArch64 perf exclusion semantics depend on VHE: user=EL0; kernel may include EL2; `exclude_hv` is not simply “all EL2 on every machine.” Kernel-mediated PMU mmap/MRS access also needs its policy/capability protocol; not all PMU registers are free EL0 reads. SPE may require platform/firmware interrupt descriptions and appropriate buffer accessibility; ETM/ETE require working CoreSight/driver configuration. None of these ARM hardware facilities was tested on this x86 host. [A1, L23–L26]

### 7.5 Overhead expectations, explicitly not measured end-to-end here

| Mode | Practical budget / failure modes |
|---|---|
| Attached but running, no active traps | Near-native execution; ptrace relationship itself is not per-instruction instrumentation |
| Armed hardware breakpoint/watchpoint, no matches | Usually small overhead; scarce slots, model effects, context-switch cost |
| Every ptrace stop | Budget order **5–100 µs/stop** including scheduling, register copies, UI/protocol effects; highly workload/platform dependent |
| Instruction-by-instruction ptrace | Often **10³–10⁵×** slowdown for tight native code; reserved for short windows |
| Syscall tracing | Roughly two debugger stops per syscall; syscall-heavy targets can slow drastically. Selective seccomp interception reduces stops, not BPF/mediation cost to zero. |
| A handful of counting PMCs | Usually sub-percent to low-single-digit percentage budget, unless multiplexed/read very frequently; frequent read syscalls can dominate tiny functions |
| Low-rate LBR/IBS/SPE sampling | Start around 100–1,000 samples/s/thread; target low-single-digit overhead, measure it; high rate, callchains, filtering/lost samples can make it much worse |
| PT/ETM/ETE continuous tracing | Low to substantial execution overhead depending on rate/configuration; potentially enormous bandwidth, expensive decoding and storage |
| Page-fault watch/checkpoint | Microseconds or worse per fault, page false positives, TLB work and scheduling/rearm cost |
| UART RSP at 115,200 baud | About 11.5 kB/s payload before packet/hex overhead: 2,440 raw xstate bytes take roughly 0.42 s just to hex-transfer. Fetch registers lazily. |

For all profilers: provide counts of dropped records and actual running time, pin only the owned target when necessary, avoid system-wide monitoring by default, and never label sampled latencies as exclusive causal “stall time” without a model-specific derivation.

## 8. Record/replay and reverse execution

### 8.1 How rr actually works

rr records a group of Linux user processes, controlling scheduling so normally only one tracee thread executes at a time. It records kernel inputs, syscall results and memory outputs, signal delivery/scheduling, mappings and nondeterministic events. Fast syscall buffering and selective interception reduce ptrace round trips.

On x86, rr uses a microarchitecture-validated **retired conditional branch (RCB)** count as a deterministic progress coordinate, together with instruction pointer/other state to disambiguate positions. Ordinary cycle counts, timestamps and aggregate retired instructions are not substitutes: they vary with microarchitectural execution, interrupts/faults and instruction behavior.

Replay suppresses/reproduces recorded external effects, reconstructs the address space, emulates/redirects syscalls and injects signals at the same execution point. PMU overflow interrupts skid, so rr interrupts early and advances precisely using stepping/breakpoints; it verifies positions rather than treating overflow IP as exact. Current rr lists Zen families with **10,000 nominal skid allowance plus an unbounded-skid flag**. That is a warning about algorithmic complexity, not a guarantee of “≤10,000.”

Reverse execution is implemented using checkpoints plus replay forward to a prior instruction/event or watchpoint, not by asking the CPU to execute instructions backward. RSP supplies reverse commands; rr implements their semantics. The reverse-view data derives from replayed state, not LBR/IBS alone. [R1–R4]

### 8.2 Zen SpecLockMap: avoid both folklore extremes

Current rr still runs `check_for_zen_speclockmap()` for Zen through newer Zen models, including Zen 4. Its read-only acceptance test uses `RETIRED_LOCK_INSTRUCTIONS.SpecLockMapCommit`, event `0x25`, umask `0x08` (`config=0x510825` in rr), around a locked add. If the event increments, rr warns that SpecLockMap must be disabled for reliable multithread/multiprocess recording.

The traditional workaround changes **LS_CFG MSR `0xC0011020`, bit 54**, potentially on every relevant CPU, with kernel/firmware persistence issues documented by rr. This is a privileged system-level change; **we did not run the workaround script, load its module, alter mitigations, or read/write host MSRs**. Do not recommend disabling security mitigations casually to make a debugger work.

**Exact host result:** the raw events opened, and both `0x825` and `0x510825` returned `[0,0,0,0,0]` for five separately bracketed locked-add instructions. Thus **the current rr runtime check's failure condition was not observed on this Zen 4 machine**. It is incorrect to claim Zen 4 always needs root to apply the old workaround; it is also unjustified to promise all Zen 4 firmware/revisions/workloads are immune just from the generation name. Zero could reflect disabled/inapplicable optimization/event behavior; no MSR inspection was used to distinguish those explanations.

rr documentation also warns about AMD RDRAND behavior. RDTSC/RDTSCP, RDRAND/RDSEED, CPUID-dependent code, shared memory with outsiders, device mappings, io_uring/rseq/async I/O, signal restart details and multiple processes are correctness work, not automatically solved by a working RCB counter. A pure-assembly debugger can avoid some sources for **its own controlled programs** but must not silently claim reliable arbitrary-application replay. [R2–R5]

### 8.3 Feasibility on this host

| Requirement | Status |
|---|---|
| Parent/child ptrace and memory/register control | Verified |
| RCB self and child access at paranoid 2 | Verified; exact isolated branch counts |
| Nonmultiplexed pinned child counter | Verified in a short measurement |
| SpecLockMap acceptance-style locked-add test | Zero on tested CPU executions; no observed trigger for workaround |
| Overflow skid handling under all workloads | **Not tested** |
| rr installed and actual application recorded/replayed | **No** |
| Migration/all-core firmware invariance, suspend behavior | **Not tested** |
| GPU/device state replay | Out of scope and not captured by CPU recording |

**Conclusion:** no permission barrier was found for an rr-style prototype. A full reliable native recorder remains a major engineering project and must pass deterministic replay regressions before being advertised.

### 8.4 Alternatives and what pure assembly can realistically deliver

| Approach | Reversal capabilities | Cost / correctness boundary |
|---|---|---|
| Full single-step trace | Exact user instruction sequence; save registers and memory deltas/checkpoints for real reverse state | Enormous slowdown/log volume. A PC/register trace alone cannot undo stores. Linux kernel/device effects still need logging/emulation. Good for tiny Sapphire snippets. |
| Snapshot + re-execute, controlled program | Restore known memory/GP/xstate and replay deterministic inputs | Useful first native reverse prototype; explicitly restrict threads, I/O, nondeterministic instructions and shared mappings. fork/COW does not capture external device state or every kernel resource. |
| rr-style Linux recorder | Efficient-ish reverse for a defined syscall/process set, then expand | Feasible in pure assembly in principle; syscall semantics, races, restart, replay validation and checkpointing dwarf the syscall wrappers. |
| LBR/PT/ETM trace only | Reverse **control-flow inspection** within history | Cannot reconstruct arbitrary old register/memory values without additional state recording/emulation. Expose as “history,” not reverse execution. |
| QEMU full-system record/replay | Whole guest deterministic execution with checkpoints, reverse step/continue via RSP | Best early general reverse backend for bare-metal/boot targets; TCG/icount, supported devices, single-vCPU initial scope. Not KVM execution/performance profiling. |

QEMU usage concept (future implementation, **not run here**):

```text
-accel tcg,thread=single -smp 1
-icount shift=auto,rr=record,rrfile=record.bin,rrsnapshot=start
# replay: same configuration and inputs/images, rr=replay
```

Use supported `blkreplay` block chains and explicit network replay filters, or no network/block device initially. Writable **controlled** qcow2 snapshot storage is needed for durable checkpoints, including diskless setups with an orphan snapshot image. Avoid default temporary overlays if artifacts must be retained or temporary paths are disallowed. Keep original images unchanged via explicitly chosen overlays. Maintain QEMU/machine/CPU/device versions and external inputs. QEMU supports `bs`/`bc` through restore-and-forward replay; snapshot/checkpoint spacing governs reverse latency. [Q3]

## 9. Bare-metal minimal stub designs

### 9.1 x86-64 stub, with 16/32-bit extensions

**Minimal components, in dependency order:**

1. **Boot contract and reserved monitor memory.** Accept an existing long-mode loader initially. For BIOS boot, own the real-mode bootstrap, A20, GDT, protected-mode transition, initial page tables, CR4.PAE, EFER.LME and CR0.PG before the far transfer to 64-bit code. For UEFI, preserve the firmware/ExitBootServices contract rather than assuming BIOS state. Keep stub code/stacks/patch tables out of the target allocator.
2. **Per-mode exception entry.** Long-mode GDT, TSS and IST stacks; IDT entries **#DB=1, NMI=2, #BP=3** plus #PF/#GP/#UD and double-fault diagnostics. #DB/#BP have no pushed error code. Save every GP register before clobbering it; normalize frames without losing the distinction between same-CPL entry and privilege/IST stack switches. CPU-saved RIP/CS/RFLAGS/RSP/SS availability follows that distinction.
3. **Prevent debugger recursion.** Save flags/debug status first; clear active stepping, disable monitor-sensitive hardware points while handling; avoid breakpointed memory and unsafe stack regions. CLD for any string operations after preserving target flags. Capture CR2 for #PF before another fault overwrites it.
4. **GP/xstate/control snapshot.** Integer-only entry until XSAVE area is available, 64-byte alignment; feature-check CR0/CR4/XCR0 before XSAVE instructions. Save extra state before calling code that uses it. Never set unsupported XCR0 bits to “enable everything.”
5. **Polled COM1 transport.** 16550-compatible UART base **`0x3F8`**; no Linux driver or `/dev/port` required in the guest. IER@+1=0 initially; LCR@+3 DLAB=1; DLL/DLM@+0/+1 divisor 1 for the standard 1.8432-MHz/115200 setup; LCR=3 for 8N1; configure FIFOs if present. Poll LSR@+5 bit5 (THRE) before transmit, bit0 before receive. Include absent-device/timeout handling.
6. **Bounded RSP parser and command dispatcher.** Fault-contained memory reads, register get/set, continue/step, patch manager, hardware-point allocation. Reads of MMIO are not ordinary RAM reads and can have side effects; require explicit access classes.
7. **Continue/step restore.** Set saved TF for step, honor RF semantics, restore original code as needed, clear causes respecting DR6 reserved bits, restore complete register/stack state, IRETQ. Breakpoint instructions need the owned-CC RIP correction, not every exception.
8. **Asynchronous break-in.** UART IRQ polling/hook can break a normally running guest, but serial input cannot force progress while IF=0 or in a dead loop with no polling. NMI/IPI/watchdog or external QEMU/RSP is a separate escape path. NMI handlers need dedicated stack/recursion discipline; NMI is not a universal recovery from SMM/hardware failure.
9. **SMP later.** Stop-the-world rendezvous over NMIs/IPIs, per-CPU frames/DRs/xstate, owner election and release barriers. Start with one guest vCPU. A polled debugger holding a global lock while another CPU is stopped inside that lock can deadlock.

For real/16-bit mode, install **IVT** vector entries (four bytes each), use correct 16-bit stack frames and CS:IP linearization, and preserve upper 32-bit register portions on 386+ targets. Do not LIDT a long-mode gate table and expect real-mode exception semantics. Protected/32-bit handlers use their own gate/frame/IRETD path and segmentation rules. Mode changes need explicit trampolines, not a single IRET form that works everywhere. Use QEMU's out-of-band gdbstub to debug the debugger during boot. [I1, D1, Q1]

### 9.2 AArch64 self-hosted stub on QEMU virt

1. **Discover entry EL and platform.** Read CurrentEL; initial EL depends on firmware/QEMU `secure` and `virtualization` configuration. Parse DTB and reserve stub memory. AArch64 on this x86 host requires TCG, not AArch64 KVM.
2. **Vectors/stacks before debug enables.** Align vector table to **2,048 bytes** and write VBAR_EL1 and/or VBAR_EL2; ISB. There are 16 slots, **128 bytes each**: current EL SP0 group@0x000, current EL SPx@0x200, lower A64@0x400, lower A32@0x600; within each, sync/IRQ/FIQ/SError offsets +0/+0x80/+0x100/+0x180. Install safe unexpected-exception handlers for all slots. EL3 cooperative BRK handling additionally uses VBAR_EL3.
3. **Save full state manually.** Exception entry saves ELR/SPSR/ESR, not X0–X30 for you. Preserve scratch registers before using them to switch to a debugger stack. Snapshot source SP, target PSTATE, FAR if valid, FP/SIMD and optional scalable state before code that clobbers them.
4. **Unlock and authorize.** Probe OSLSR_EL1; clear implemented OS Lock using `MSR OSLAR_EL1,XZR`, ISB. Do not confuse this architectural OS Lock with an external CoreSight component software-lock LAR key (`0xC5ACCE55`), which is a different interface. Debug authorization/fuses and higher-EL MDCR traps can prevent access even if OS Lock is clear.
5. **Route correctly.** EL1 monitor: arrange MDCR_EL2.TDE=0 and permit register accesses. EL2 monitor: select TDE=1 and install EL2 vectors. Secure lower-EL debugging also needs compatible MDCR_EL3.SDD/authorization policy. An EL1 stub cannot overrule an uncooperative EL2/EL3. Clear stale comparator enables before globally enabling monitor debug.
6. **Self-hosted enables.** Set MDSCR_EL1.MDE, and KDE for applicable current debug-target EL operation; unmask D in **returned debuggee** state. Keep debugger execution itself masked/nonrecursive. For stepping, MDSCR.SS plus SPSR.SS; rearm the state machine around ERET, not simply increment PC.
7. **Exception classification.** ESR.EC distinguishes BRK/step/BP/WP; BRK immediate tags owned points. Treat watchpoint FAR/syndrome precision carefully and disable/step/re-enable comparators without retrapping. Recognize synchronous faults during debug memory accesses with a fault-recovery fixup instead of recursively dying.
8. **PL011 transport.** QEMU virt first nonsecure UART base **`0x09000000`**. DR@0x00; FR@0x18, TXFF bit5 / RXFE bit4. Poll `!TXFF` for write and `!RXFE` for read. CR@0x30; IBRD@0x24, FBRD@0x28, LCR_H@0x2C; IMSC@0x38, ICR@0x44. For standard 24-MHz clock and 115200 baud use IBRD=13/FBRD=1; 8N1+FIFO LCR_H=0x70, CR UARTEN|TXE|RXE=0x301. Discover actual clocks/platform rather than assuming those divisors on hardware.
9. **Caches/MMU.** Map UART as Device memory when MMU is enabled; never cache MMIO as normal RAM. Use D/I maintenance for code patches and cross-PE synchronization. Cache-line size, address translation and shareability differ across targets.
10. **EL3 limitation is explicit.** You may service literal BRK at EL3 and inspect cooperative snapshots; do not advertise MDSCR.SS as a universal way to single-step EL3. For secure monitor instruction stepping use QEMU gdbstub/emulation or authorized external debug, depending on platform.

QEMU `virt` normally needs an explicit 64-bit CPU model. `secure=on` and `virtualization=on` are optional machine capabilities, not defaults; early tests should choose them deliberately and use one vCPU with `-display none`, no GPU devices, and serial-only I/O. PL011 is a QEMU-virt address, not an AArch64 architectural constant. [A1–A3, Q1, Q4]

## 10. Remote targets: RSP first, QMP for machine management

### 10.1 Two roles, one common target abstraction

* **Defogger as RSP client:** connect to QEMU system/user gdbstub, OpenOCD, J-Link GDB Server, existing embedded stubs, or a remote Defogger server. This gets AArch64 guest debugging on the current x86 host quickly.
* **Defogger bare-metal stub as RSP server:** expose the same register/memory/run-control model to Defogger, ordinary GDB and compatible IDEs.
* Native ptrace, in-process cooperative hooks, RSP client, and own stub share a capability-oriented internal interface: read/write memory, enumerate/get/set register banks, run/stop/step, break/watch, thread/vCPU enumeration, optional trace/history/replay.
* RSP is the lowest common debugger protocol, **not** proof every server has the same watchpoint count, target-description completeness or reverse capabilities.

### 10.2 Minimum robust protocol

| Area | Packets / rules |
|---|---|
| Framing | `$payload#cc`; checksum = transmitted payload bytes modulo 256, two hex digits; initial `+`/`-` ACK mode; bounded parser/retransmission; binary escape `}` followed by byte XOR 0x20 |
| Negotiation | `qSupported`, respect `PacketSize`, negotiate `QStartNoAckMode` rather than assuming no ACK; handle unknown features |
| Initial stop / run | `?`, `c`, `s`; later `vCont?`, `vCont;c/s/C/S...` per thread; control-C byte `0x03` for asynchronous interrupt in all-stop mode |
| Stop replies | `Sxx`, preferably `Txx` with `thread`, `swbreak/hwbreak/watch/rwatch/awatch` details and expedited registers; `Wxx`/`Xxx` terminal replies |
| Registers | `g/G`, `p/P`; register numbers hexadecimal; byte data in **target byte order**, not hexadecimal numeric-order strings |
| Memory | `mADDR,LEN`, `MADDR,LEN:hex`, optional `X` binary write; fault/partial-write semantics; don't use arbitrary byte reads as an implicit safe MMIO operation |
| Break/watch | `Z0/z0` software, Z1 hardware execute, Z2 write, Z3 read, Z4 access; kind normally instruction size for software breakpoints (x86 1, A64 4), length for watchpoints |
| Threads | `qfThreadInfo/qsThreadInfo`, `qC`, `H`, later `qXfer:threads:read`; negotiated multiprocess IDs `pPID.TID` |
| Description | `qXfer:features:read:target.xml:offset,length`; chunks prefixed `m`=more / `l`=last; follow `xi:include` annexes safely |
| Lifecycle | `D`, optional `!` extended mode / attach/run/restart; carefully define kill/reset behavior for bare metal |
| Errors | `OK`, `E..` for real errors; **empty reply for unsupported packets**, not fake success. Idempotent repeated Z/z handling after lost ACKs. |
| Reverse | `bs` / `bc`, only advertise `ReverseStep+` / `ReverseContinue+` if backend has real replay/history semantics |

RSP signal values are the protocol's GDB target-signal enumeration, **not guaranteed identical to host Linux signals**; translate explicitly. RSP stop-PC conventions are backend-normalized: don't apply native INT3 RIP-- a second time to a QEMU/server reply that already adjusted it.

`target.xml` must use GDB's standard architecture/features where required: `i386:x86-64` / `org.gnu.gdb.i386.core` and optional SSE/AVX/AVX-512 features; `aarch64` / `org.gnu.gdb.aarch64.core`, `...fpu`, optional SVE/SME features. Define stable `regnum`, `bitsize`, type/group and unavailable registers. AArch64 RSP commonly names the 32-bit status register `cpsr`, although the Linux internal PSTATE field is u64. x86 Linux's r15-first ptrace order is **not** GDB's rax-first RSP core order. Validate required standard register sets rather than returning an arbitrary three-register “core” feature that GDB rejects.

The XML interface is declarative enough for a small streaming parser with strict size/depth limits; do not load network entities or arbitrary file paths. ARM scalable register size changes require updated target metadata/semantics, not a hardcoded universal `g` packet length. [G1–G3]

### 10.3 QEMU-specific behavior and QMP

* System QEMU: `-S` pauses before starting guest execution; `-s` opens TCP 1234, but prefer an explicitly permission-controlled Unix socket via `-chardev socket,...,id=gdb0 -gdb chardev:gdb0`. Use separate sockets for guest UART, gdbstub and QMP; do not mix RSP data with console text.
* QEMU TCG system mode advertises effectively unlimited hardware-assisted breakpoints/watchpoints; KVM/other accelerators have different limits. This does **not** mean physical DRs are unlimited.
* QEMU linux-user `-g ENDPOINT`/`QEMU_GDB` exposes guest registers; ordinary guest ptrace is not implemented as a native cross-architecture debugging interface. QEMU user-mode watchpoints have limitations/are not supported in the documented TCG user path. Use full-system emulation for hardware/MMU/EL validation.
* `qqemu.sstepbits` / `qqemu.sstep` / `Qqemu.sstep=...` expose stepping policy; defaults can suppress IRQs/timers (`ENABLE=1,NOIRQ=2,NOTIMER=4`). Report that this changes what “single-step” observes.
* `qqemu.PhyMemMode` / `Qqemu.PhyMemMode:1/0` select physical-vs-translated memory for the gdbstub; do not assume all RSP servers support these.
* Multicore clusters can map to multiple inferiors, with vCPUs as threads. Start single-vCPU/all-stop; add multiprocess/nonstop only with a real stop-state model.

**QMP:** JSON machine-control protocol, not CPU instruction-debug ABI. Read greeting, send `{"execute":"qmp_capabilities"}`, correlate `id` with return/error and asynchronous events. Useful commands: `query-status`, `stop`, `cont`, `query-cpus-fast`, `system_reset`, `quit`, snapshots/replay commands where supported. Discover with `query-commands`/`query-qmp-schema`. Human monitor (`info registers`, `xp`, `savevm/loadvm`) or `human-monitor-command` can supplement diagnostics, but parsing human output is not a stable register/run-control backend. Keep RSP authoritative for instruction stepping and breakpoint semantics.

**Transport risk:** RSP/QMP generally grant powerful unauthenticated control. Keep Unix socket permissions tight or bind TCP to loopback with an authenticated tunnel; never expose a debug port publicly. No server/socket was started by this investigation. [Q1–Q5]

## 11. Recommended implementation order on this exact host

*(Historical plan from 2026-11-30, annotated with current implementation status in `tools/defogger/`.)*

| Order | Deliverable / acceptance test | Current status | Expected overhead | Principal risks |
|---:|---|---|---|---|
| 1 | **x86-64 Linux core debugger in assembly:** launch/SEIZE/INTERRUPT/wait state machine, GP regs, maps/bulk memory, signal preservation, ELF/load-bias symbols; debug a short owned Sapphire program | **Implemented** (`tools/defogger/target/linux/`, `tools/defogger/main.asm`) | Near native between stops | Raw syscall/PEEK ABI, TID lifecycle, real signals misclassified as debugger traps |
| 2 | **Correct INT3 and TF stepping:** all-stop patch manager, original-byte ownership, temp-step reinsertion, fault/signal/exec cases | **Implemented** (`tools/defogger/target/linux/breakpoints.asm`, `ptrace.asm`) | Stops expensive, no per-instruction cost unless stepping | Thread races, code mutation, wrong PC correction, nested/user INT3 |
| 3 | **Full register inspection/preservation:** XSTATE CPUID schema and x87/MMX/SSE/YMM/ZMM/K/PKRU, compat-i386 adapter; round-trip unchanged AVX-512 state | **Implemented (x86-64 XSTATE)** (`tools/defogger/target/linux/xstate.asm`); compat-i386 reference only | Bulk/lazy GETREGSET, minimal running cost | Losing upper vectors, bad init-state display, compacted/standard confusion, target-vs-host layout |
| 4 | **x86 hardware points through ptrace; perf large AMD write ranges:** four-slot allocator, watch stop tests, unaligned/split fallback; expose native AMD page-range advantage | **Implemented** (`tools/defogger/target/linux/breakpoints.asm`) | Usually low until hit | Slot conflicts, post-store semantics, pure-read emulation; perf execute length quirk |
| 5 | **Small RSP client + target.xml adapter:** connect to existing QEMU x86 real/32/64 and AArch64 targets; no local assembler rewrite required for each target | **Implemented** (`tools/defogger/target/rsp/`, [`../rsp.md`](../rsp.md)) | Socket/serial latency per command | Register-order/endian/PC/feature mismatches, unsupported packets, emulator-vs-hardware assumptions |
| 6 | **Cheap counters and 16-deep branch-history UI:** user-only cycles/instructions/RCB, LBR samples with loss/timing visibility | **Implemented** (`tools/defogger/capture/perf/`, [`../perf.md`](../perf.md)) | Start counting/low-rate sampling; aim low single digits | Sampled history sold as exhaustive, fused branch addresses, counter multiplexing |
| 7 | **IBS fetch/op profiler:** select sysfs PMU type/format, explicit `swfilt`, bounded mmap rings, decode supported raw version; show load/fetch latency and data-source confidence | **Implemented** (`tools/defogger/capture/perf/`, [`../perf.md`](../perf.md)) | Low-rate sampling; measure discarded/filter overhead | Unsupported excludes, sampling bias, invalid raw fields, false exact-stall claims |
| 8 | **QEMU-backed reverse execution:** RSP bs/bc with recorded single-vCPU bare-metal guest and explicit durable snapshots | **Implemented** (`tools/defogger/replay/{qemu,qemu_ctl}.asm`, [`../record-replay.md`](../record-replay.md)) | TCG cost, replay distance and disk storage | Wrong device replay setup, trace/snapshot mismatch, default temporary overlays |
| 9 | **Minimal serial bare-metal stubs:** long-mode x86 first, AArch64 EL1/EL2 next; use QEMU out-of-band stub to debug them; add x86 real/32 trampolines afterward | **Implemented (KDP v1 over COM1/PL011)** (`tools/defogger/stub/`, [`../kdp.md`](../kdp.md)) | Near native while running; serial register fetches slow | Exception recursion, incomplete state save, cache maintenance, EL routing/EL3 overclaim |
| 10 | **Restricted native reverse prototype:** owned single-thread, fixed syscall/input set, RCB+pinned perf, explicit checkpoints, deterministic self-tests | **Implemented** (`tools/defogger/replay/native/`, [`../native-replay.md`](../native-replay.md); plus Tier A `defogger-rec`) | Workload dependent; potentially several-fold | Counter skid, nondeterministic CPU instructions, signals/rseq/shared memory, unsupported syscall semantics |
| 11 | Expand to multithread/native rr-grade replay, remote SVE/SME, CoreSight/PT decoders, SMP stubs **only after capability/test foundations** | **Partial:** multi-thread/process `defogger-rr` + `rseq`/`io_uring`, remote SVE (`target/rsp` + `contract/` + `diff/`), and KDP SMP rendezvous are implemented; CoreSight/PT/SPE decoders and physical bare-metal hardware remain reference context | Potentially high engineering/runtime cost | Correctness scope explosion; unbounded logging and platform-specific privilege constraints |

**Do not begin with:** changing global perf policy; writing LS_CFG/MSRs; loading uncore modules on the shared machine; attempting to attach to the other agent; continuous every-instruction tracing; building an Intel PT decoder on this AMD host; promising GPU replay from CPU counters.

Suggested architecture: ISA-neutral frontend/expression/symbol layer; register-bank schema with aliases and validity; per-target capabilities; run-control state machine independent of transport; native-Linux backend, RSP-client backend, bare-metal exception backend; optional trace/replay modules. Pure assembly does not require baking Linux UAPI constants into bare-metal logic or confusing AArch64 EL0 with x86 ring 0.

## 12. Sources and verification notes

Primary architecture references were preferred. AMD APM and Intel SDM PDF section names/numbers below were checked against current official downloads in memory. Some Arm/AMD portal pages are JavaScript-rendered; indexed official register descriptions and Linux source provide independently inspectable details. **The public Family 19h PPR located is for models 10h–1Fh (Genoa), not a claim that its entire event table applies to model 61h Raphael.** The Raphael-specific facts above are constrained by local CPUID/sysfs/tests and kernel/rr model support. No public model-61h PPR was established in this investigation.

### Architecture

* **[I1] Intel SDM**, current v093, publisher index: https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html . Vol.3B **Ch.20** Debug/Branch Profile (DR6 **§20.2.3**, DR7 §20.2.4), Ch.21 Architectural Last Branch Records, Ch.22 Performance Monitoring: https://cdrdv2.intel.com/v1/dl/getContent/671427 . Vol.3C **Ch.36 Intel Processor Trace**: https://cdrdv2.intel.com/v1/dl/getContent/671506 . Vol.1 Ch.13 XSAVE: https://cdrdv2.intel.com/v1/dl/getContent/671436 . Older SDMs number general debug as Ch.17; this report uses the current Ch.20 numbering.
* **[D1] AMD64 Architecture Programmer's Manual Vol.2**, pub24593, rev3.46 October2026: https://docs.amd.com/v/u/en-US/24593_3.46_APM_Vol2 ; official PDF https://docs.amd.com/api/khub/documents/LNBl5evreogi0r25VIFF2g/content . **§13.1.1** debug registers, **§13.1.4** step, **§13.1.5** INT3, **§13.1.6** control-transfer breakpoints, **§13.1.7** address masks, **§13.1.8** LBR stack, **§13.2** PMCs, **§13.3** IBS.
* **[D2] AMD PPR Family19h models10h–1Fh revA1**, pub55901 rev0.47: https://docs.amd.com/v/u/en-US/55901 . Relevant symbolic sections: CPUID Fn8000_0022, core/L3/DF/UMC performance counters, IBS MSRs. This is related Zen4 silicon, not a full Raphael event-table substitute.
* **[D3] AMD uProf user guide**, Instruction-Based Sampling and model-specific profiling notes: https://docs.amd.com/r/en-US/57368-uProf-user-guide/1.2.2.-Instruction-Based-Sampling-IBS ; https://docs.amd.com/r/en-US/57368-uProf-user-guide/Predefined-Core-PMC-Events .
* **[A1] Arm ARM DDI0487**, A-profile AArch64 debug, exception model, memory/cache maintenance, system register chapters: https://developer.arm.com/documentation/ddi0487/latest .
* **[A2] Arm architecture register descriptions DDI0601**, DBGBCR: https://support.arm.com/documentation/ddi0601/2026-03/AArch64-Registers/DBGBCR-n--EL1--Debug-Breakpoint-Control-Registers?lang=en ; DBGWCR: https://support.arm.com/documentation/ddi0601/2024-09/AArch64-Registers/DBGWCR-n--EL1--Debug-Watchpoint-Control-Registers . Relevant fields BT/LBN/BAS/MASK/PMC/PAC/SSC/HMC; DBGBCR.MASK requires BWE.
* **[A3] Arm Learn the Architecture: AArch64 self-hosted debug**, “Debug exceptions” and “Enabling and routing”: https://support.arm.com/documentation/102120/0101/Debug-exceptions ; https://support.arm.com/documentation/102120/0101/Enabling-and-routing-for-debug-exceptions . Explicit EL1/EL2 debug-target rule and MDSCR/MDCR enables.
* **[A4] Arm debug-ID references**, DFR0 example and extended DFR1 counts: https://support.arm.com/documentation/102099/0000/AArch64-registers/AArch64-identification-registers/ID-AA64DFR0-EL1--AArch64-Debug-Feature-Register-0?lang=en ; https://support.arm.com/documentation/ddi0601/2026-06/AArch64-Registers/ID-AA64DFR1-EL1--AArch64-Debug-Feature-Register-1?lang=en . Readable register-description mirror, cross-checked against official indexed definitions: https://df.lth.se/~getz/ARM/SysReg/AArch64-dbgbcrn_el1.html and https://df.lth.se/~getz/ARM/SysReg/AArch64-dbgwcrn_el1.html .

### Linux UAPI, implementation and manuals

* **[L1] ptrace(2)** stop classes, permission checks, requests, options, signals: https://man7.org/linux/man-pages/man2/ptrace.2.html .
* **[L2] Exact generic ptrace UAPI**: https://github.com/torvalds/linux/blob/master/include/uapi/linux/ptrace.h ; x86 requests https://github.com/torvalds/linux/blob/master/arch/x86/include/uapi/asm/ptrace-abi.h ; generic resume/SYSEMU implementation https://github.com/torvalds/linux/blob/master/kernel/ptrace.c . Installed `/usr/include/linux/ptrace.h` and x86 UAPI were read for numeric cross-checks.
* **[L3] perf_event_open(2)** attr ABI/flags/ioctls/ring protocol: https://man7.org/linux/man-pages/man2/perf_event_open.2.html ; exact header https://github.com/torvalds/linux/blob/master/include/uapi/linux/perf_event.h .
* **[L4] Linux perf security**, “Unprivileged users,” paranoid levels and capabilities: https://docs.kernel.org/admin-guide/perf-security.html .
* **[L5] x86-64 syscall table**: https://github.com/torvalds/linux/blob/master/arch/x86/entry/syscalls/syscall_64.tbl ; installed `/usr/include/asm/unistd_64.h` cross-check. AArch64/generic numbering: https://github.com/torvalds/linux/blob/master/include/uapi/asm-generic/unistd.h ; https://github.com/torvalds/linux/blob/master/scripts/syscall.tbl .
* **[L6] ELF note IDs / x86 FP regsets**: https://github.com/torvalds/linux/blob/master/include/uapi/linux/elf.h ; https://github.com/torvalds/linux/blob/master/arch/x86/kernel/fpu/regset.c ; https://github.com/torvalds/linux/blob/master/arch/x86/include/asm/user_64.h .
* **[L7] x86 stepping implementation**: https://github.com/torvalds/linux/blob/master/arch/x86/kernel/step.c (`enable_single_step`, `set_task_blockstep`, `user_enable_block_step`).
* **[L8] Hardware breakpoint implementation**: https://github.com/torvalds/linux/blob/master/arch/x86/kernel/hw_breakpoint.c (`arch_build_bp_info`, extended AMD ranges, execute length); https://github.com/torvalds/linux/blob/master/arch/x86/include/asm/debugreg.h ; https://github.com/torvalds/linux/blob/master/arch/x86/include/asm/msr-index.h ; https://github.com/torvalds/linux/blob/master/arch/x86/kernel/cpu/amd.c (`amd_set_dr_addr_mask`).
* **[L9] AArch64 debug/ptrace**: https://github.com/torvalds/linux/blob/master/arch/arm64/kernel/hw_breakpoint.c ; https://github.com/torvalds/linux/blob/master/arch/arm64/include/asm/hw_breakpoint.h ; https://github.com/torvalds/linux/blob/master/arch/arm64/kernel/debug-monitors.c ; https://github.com/torvalds/linux/blob/master/arch/arm64/kernel/ptrace.c .
* **[L10] AArch64 code patch/coherency reference**: https://github.com/torvalds/linux/blob/master/arch/arm64/kernel/patching.c ; https://github.com/torvalds/linux/blob/master/arch/arm64/mm/flush.c .
* **[L11] Wait/signal UAPI**: https://man7.org/linux/man-pages/man2/waitpid.2.html ; https://github.com/torvalds/linux/blob/master/include/uapi/linux/wait.h ; https://github.com/torvalds/linux/blob/master/include/uapi/asm-generic/siginfo.h .
* **[L12] Seccomp BPF**: https://docs.kernel.org/userspace-api/seccomp_filter.html ; https://github.com/torvalds/linux/blob/master/include/uapi/linux/seccomp.h . Memory interfaces: https://man7.org/linux/man-pages/man2/process_vm_readv.2.html ; https://man7.org/linux/man-pages/man5/proc_pid_mem.5.html ; https://man7.org/linux/man-pages/man5/proc_pid_maps.5.html .
* **[L13] userfaultfd**, creation, WP and newer RWP sections: https://docs.kernel.org/admin-guide/mm/userfaultfd.html ; https://github.com/torvalds/linux/blob/master/include/uapi/linux/userfaultfd.h . Newer published interfaces were distinguished from this host's negotiated features.
* **[L14] x86 XSTATE**: https://docs.kernel.org/arch/x86/xstate.html ; https://github.com/torvalds/linux/blob/master/Documentation/arch/x86/xstate.rst .
* **[L15] AArch64 ptrace UAPI**, exact regset structures/SVE layout: https://github.com/torvalds/linux/blob/master/arch/arm64/include/uapi/asm/ptrace.h .
* **[L16] SVE Linux ABI**, especially §7 ptrace: https://docs.kernel.org/arch/arm64/sve.html .
* **[L17] SME Linux ABI**, especially §§1–7: https://docs.kernel.org/arch/arm64/sme.html ; hwcaps https://docs.kernel.org/arch/arm64/elf_hwcaps.html .
* **[L18] AMD LBR v2**, feature/depth/filter/record handling: https://github.com/torvalds/linux/blob/master/arch/x86/events/amd/lbr.c ; CPUID fields https://github.com/torvalds/linux/blob/master/arch/x86/include/asm/cpuid/leaf_types.h .
* **[L19] AMD IBS**, especially `perf_ibs_init`, `IBS_SW_FILTER_MASK`, `forward_event_to_ibs`: https://github.com/torvalds/linux/blob/master/arch/x86/events/amd/ibs.c .
* **[L20] AMD BRS**, hardware detection, sampling period/filter limitations: https://github.com/torvalds/linux/blob/master/arch/x86/events/amd/brs.c .
* **[L21] AMD uncore**, PMU discovery and total-vs-per-UMC count: https://github.com/torvalds/linux/blob/master/arch/x86/events/amd/uncore.c .
* **[L22] Linux perf Intel PT guide**, decoder, bandwidth and overhead: https://github.com/torvalds/linux/blob/master/tools/perf/Documentation/perf-intel-pt.txt .
* **[L23] AArch64 perf filters and user counter access**: https://docs.kernel.org/arch/arm64/perf.html .
* **[L24] Linux SPE guide**, operation selection/latencies/collisions: https://github.com/torvalds/linux/blob/master/tools/perf/Documentation/perf-arm-spe.txt .
* **[L25] CoreSight sources/links/sinks**: https://docs.kernel.org/trace/coresight/coresight.html .
* **[L26] BRBE kernel driver**, supported 8/16/32/64 record depths and optional cycle decoding: https://github.com/torvalds/linux/blob/master/drivers/perf/arm_brbe.c .

### rr, QEMU and protocol

* **[R1] rr project** overview/design/reverse execution: https://rr-project.org/ .
* **[R2] rr PMU event/model/skid table**: https://github.com/rr-debugger/rr/blob/master/src/PerfCounters.cc (`pmu_configs`, AMDZen4 event `0x5100D1`).
* **[R3] rr x86 checks**: https://github.com/rr-debugger/rr/blob/master/src/PerfCounters_x86.h (`check_for_zen_speclockmap`, `check_for_arch_bugs`).
* **[R4] rr Zen documentation**: https://github.com/rr-debugger/rr/wiki/Zen ; older permission advice, contrasted with measured results: https://github.com/rr-debugger/rr/wiki/Will-rr-work-on-my-system .
* **[R5] rr workaround implementation, read only and not executed**: https://github.com/rr-debugger/rr/blob/master/scripts/zen_workaround.py .
* **[Q1] QEMU gdbstub**: https://www.qemu.org/docs/master/system/gdb.html .
* **[Q2] QEMU user emulation**, syscall/ptrace limitations and `-g`: https://www.qemu.org/docs/master/user/main.html .
* **[Q3] QEMU record/replay**, icount, block/network handling, snapshot and reverse-debug sections: https://www.qemu.org/docs/master/system/replay.html .
* **[Q4] QEMU virt platform**: https://www.qemu.org/docs/master/system/arm/virt.html ; address definitions https://github.com/qemu/qemu/blob/master/hw/arm/virt.c .
* **[Q5] QMP protocol**: https://www.qemu.org/docs/master/interop/qmp-spec.html ; commands https://www.qemu.org/docs/master/interop/qemu-qmp-ref.html .
* **[G1] GDB Remote Serial Protocol**, Appendix E: https://sourceware.org/gdb/current/onlinedocs/gdb.html/Remote-Protocol.html ; packet definitions https://sourceware.org/gdb/current/onlinedocs/gdb.html/Packets.html .
* **[G2] Stop replies and negotiation**: https://sourceware.org/gdb/current/onlinedocs/gdb.html/Stop-Reply-Packets.html ; https://sourceware.org/gdb/current/onlinedocs/gdb.html/General-Query-Packets.html .
* **[G3] Target description format**, Appendix G §G.2: https://sourceware.org/gdb/current/onlinedocs/gdb.html/Target-Description-Format.html ; required standard features https://sourceware.org/gdb/current/onlinedocs/gdb.html/Standard-Target-Features.html .

**Verification boundary (original investigation, 2026-11-30):** this report originated as a pre-implementation CPU capability/design investigation. Since then, the Linux x86-64 ptrace/XSTATE/watchpoint core, RSP client, Zen 4 PMC/LBR/IBS profiler, QEMU TCG/icount replay, KDP bare-metal stubs (under QEMU), and native Zen 4 `defogger-rr` engine have been implemented and verified by the `tests/defogger/` suites (see §11 and the linked component docs). Physical ARM hardware, Intel hardware, physical bare-metal boot, CoreSight/PT/SPE decoders, and `userfaultfd`/QMP integration remain unverified reference context.
