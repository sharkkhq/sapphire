# Defogger: a freestanding debugger and execution-history architecture

**Original design date:** 2026-11-30, America/Chicago.  
**Status:** foundational architecture specification; M0–M7 are implemented in `tools/defogger/` and verified by `make test-defogger` (see [`ROADMAP.md`](ROADMAP.md) for current milestone status and [`tools/defogger/README.md`](../../tools/defogger/README.md) for the live module layout).  
**Scope:** Defogger freestanding debugger, trace store, remote protocol, hardware description, scripting, differential, and UI architecture.

## Executive decision

Build **one state/query/control API, one native binary wire protocol, and adapters for GDB RSP**, not a new debugger per architecture and not GPU extensions stuffed into RSP. Deliver a useful native x86-64 Linux debugger first. Treat instruction history, deterministic replay, device transaction history, and statistical performance observations as **different evidence classes**, represented together but never silently substituted for one another.

The target stub is a bounded, allocation-free monitor; the host owns indexing, disassembly, decoding, scripting, differential analysis, and presentation. A headless command interface and a TUI precede a Wayland front end. Trace data is immutable and append-only; indexes, summaries, and query materializations are disposable derivatives. Default to inspection, with explicit capture policies and visible observer effects.

**Important impossibility boundary:** zero observable influence, complete instruction/device tracing, and arbitrary real-world deterministic replay cannot all be guaranteed simultaneously. Stopping a core changes timing; `INT3` changes code bytes; watchpoints occupy architectural debug state; reading some MMIO acknowledges interrupts; CPU tracing cannot see all DMA or PCIe traffic. Defogger must expose those facts instead of promising invisible omniscience.

## 0. Repository facts and architectural constraints

The following are observations from this checkout, not assumptions from the project description:

| Evidence inspected | Consequence |
|---|---|
| `src/sapphire.asm` builds natively for the host via `HOST_ABI` (`sysv_x64` on x86-64, `aapcs64` on AArch64) in the root `Makefile`. (Originally, before the portable toolchain migration, it was AArch64-only.) | The assembler's **implementation host ABI** (`HOST_ABI`) is independent of its output target (`--target`). On x86-64 hosts, `./sapphire` runs natively without QEMU. |
| `src/x86_dis.asm` and `src/a64_dis.asm` are coupled to assembler-side state/output helpers. | Defogger uses standalone native structured decoder libraries in `tools/defogger/arch/{x86,a64,gpu}/` rather than coupling to assembler internals. |
| `src/debug_info.asm` (`-g`/`--defogger`, `--remap-path`) emits post-layout, post-prune `.defogger` v1 sidecars (with hash-indexed string interning via `str_intern_ht`), read by `tools/defogger/provenance/sidecar.asm`. | Authoritative binary provenance (CPU + GPU shaders) without fragile listing text parsing. |
| `src/core_emit.asm` limits displayed instruction-byte columns; listings can abbreviate long encodings. | A listing is a source-location hint, not an authoritative source of all instruction bytes. Read actual ELF/raw bytes and verify file identity. |
| `docs/assembly-guidance.md` specifies defined/preserved/unspecified/undefined contract states and source-machine-effect links. | Runtime validation must match existing contract semantics; snapshots alone cannot prove input definedness. |
| `std/README.md` specifies zero-byte imports, explicit `emit`, caller-owned state, AAPCS64/SysV native ABI, and raw Linux errors. | Use the same ownership and composition model. Native ABI calling conventions do not imply linking libc. |
| `std/os/linux.asm`, `std/abi/linux.asm` provide direct system interfaces; debugger-specific ptrace/process-vm/perf-event bindings live under `tools/defogger/target/linux/`, `tools/defogger/capture/perf/`, and `tools/defogger/replay/native/`. | Keep OS/debugger ABI definitions modular inside Defogger's platform/target layers. |
| `std/os/wayland.asm` is presently x86-64, raw Wayland/SHM/memfd, no libwayland, with explicit window/input state. | Optional native-host GUI foundation (`tools/defogger/ui/gui_wl.asm`), CPU rasterized with zero GPU dependency. |
| `std/gpu/amd/pm4_regs.asm` contains type-3 packet layout, generation-related constants, and sources; Adreno modules provide corresponding descriptions/emitters. | Reuse constants and golden packet construction (`tools/gpu-specgen` generates KHD tables under `tools/defogger/descriptions/`). |
| ABI profiles include SysV x64, Win64 x64, AAPCS64, Windows A64, Darwin x64/A64, and ABI-free mode. GPU profiles include RDNA2/3, a7xx, SPIR-V 1.0, and shader IR. | ABI, OS, CPU ISA, host architecture, GPU ISA, and GPU runtime are separate dimensions. Supporting an ABI does not mean having its OS debugging backend. |
| Root `Makefile` has `test-gpu` with live-silicon work and unrelated application targets. | Default `test-defogger` suites never depend on live GPU or display access; live GPU tests are opt-in (`DEFOGGER_GPU_LIVE=1`) with serialization and fail-closed guards. |
| Primary assembler source lives under `src/` and Defogger source under `tools/defogger/`. | Follow actual paths in `src/` and `tools/defogger/`. |

### 0.1 Invariants and explicit meanings

1. **Pure assembly product:** every shipped Defogger executable, stub, decoder compiler, script interpreter, codec, and optional QEMU plugin is Sapphire assembly. No libc, C startup, C/C++ runtime, dlopen-based host extension system, JIT language runtime, or third-party UI runtime. External QEMU/GDB/SSH programs can be test tools or remote peers; they are not embedded Defogger runtime components.
2. **Bare-metal capable:** `core/`, `trace/`, `decode/`, and `script/` do not issue OS calls. Platform modules provide memory, storage, time, transport, and input. A remote host can do heavyweight analysis for a tiny bare-metal target.
3. **Deterministic analysis:** same canonical trace + description/provenance versions + command/script + options gives the same ordered results, independent of worker count. Avoid hash-order output and floating-point-dependent comparisons; use integer/rational time conversion.
4. **Capture reality is not deterministic:** live timestamps, scheduling, external packets, and loss vary. Deterministic capture/replay is a separately negotiated mode, with an explicit supported execution envelope.
5. **No silent mutation:** no target function evaluation, inferior-side helper injection, automatic register/memory writes, PM4 submission, counter reprogramming, page protection changes, or device resets. Execution control and break/watchpoint setup are declared inspection mechanisms with a recorded mutation ledger.
6. **Unknown is a first-class value:** unobserved, unsupported, stale, lost, architecturally undefined, reconstructed, inferred, and measured data are distinct. No fabricated zero registers, fake retire events, or synthetic GPU wave histories presented as observed.
7. **Universality is schema + backend coverage:** all Sapphire-supported targets get an identity, decoder/provenance path, and capability result. Physical stepping/replay is only offered where an implemented backend and hardware permission support it.

### 0.2 Inspection policies

| Policy | Permits | Refuses by default |
|---|---|---|
| `offline` | Trace/snapshot reads, queries, scripts, differential analysis | Any live target access |
| `observe` | Available passive/imported trace sources; safe memory/register reads subject to backend policy | Stopping, patching, debug-register changes, unsafe MMIO, trace/counter enablement without an effect declaration |
| `control` | Explicit attach/stop/resume/step; requested software/hardware break/watchpoints; full restore ledger | Arbitrary inferior calls, device writes, hidden instrumentation |
| `record-controlled` | Declared scheduling, trapping, emulator/device isolation, capture buffering | Uncaptured external effects being treated as replayable |

`observe` is a restricted best effort, **not** a physical noninterference guarantee: reads can fault pages or affect caches/interconnects. `control` is the useful interactive debugger default for a deliberately launched child, with an upfront effect summary. Never automatically escalate permissions or change `ptrace_scope`, perf policies, CPU affinity, governors, or system configuration.

## 1. Components, ownership, and interfaces

```text
headless commands ─┐
terminal TUI ──────┼── command/query API ── host core ── canonical target API
Wayland GUI ───────┘                      │                   │
                                        ├─ state/epochs      ├─ Linux ptrace (in process)
                                        ├─ provenance       ├─ RSP client → QEMU/OpenOCD/
                                        ├─ trace store      │              J-Link/gdbserver
                                        ├─ index/LOD        ├─ KDP → tiny bare-metal stub
                                        ├─ decoders         └─ KDP → remote host agent
                                        ├─ script VM
                                        ├─ replay controller
                                        └─ differential engine

capture sources → per-source rings → canonical event batches → immutable trace
                 no target formatting / no host GUI callbacks on capture paths
```

### 1.1 Target-side monitor

**Common stub:** frame parser, bounded command dispatch, transport polling, immutable target description, stop-record serialization, register snapshot, safe bounded read, debug-resource manager, bounded condition VM, and optional event ring draining. No file system, symbol parsing, strings beyond diagnostics, compression requirement, general scripting, dynamic allocation, or host UI.

**x86-64 bare metal:** supplied board/platform entry hook, IDT integration for `#DB/#BP`, per-core emergency stack, complete interrupted GP/flags/PC context, debug register ownership, optional XSAVE-family state handling after CPUID/XCR0 validation. Preserve original debug resources; use slot allocation rather than assuming four free DR address slots. Account for instruction-vs-data trap timing, RF/TF, DR6 causes, and self-modifying instructions. A monitor cannot simply enable SIMD and change OS-managed lazy state. Keep the trap path integer-only unless an explicit full save/restore facility exists.

**AArch64 bare metal:** supplied exception-vector integration at the actual available EL, debug exception handling, ELR/SPSR/context save, breakpoint/watchpoint counts from architectural feature registers, OS-lock/authentication checks, single-step controls, optional FP/SIMD state. EL1 cannot promise EL2/EL3 state. Respect PAC/TBI tagging, translation granules, ASIDs, and cache-maintenance requirements for code patching; never imply that `BRK` alone is a complete debugger.

**SMP:** stop is a per-core operation plus an optional board-specific rendezvous/IPI facility. Record which cores acknowledged and when. If other cores continue, mark snapshots as non-atomic. Never spin forever waiting for a powered-off or wedged core. Reentrancy guard routes nested faults to a minimal diagnostic path. NMI/FIQ/higher-EL/firmware and DMA can remain active during a stopped session.

**Memory:** read faults return a partial span plus reason. A safe accessor requires an installed fault-recovery mechanism; absent that capability, refuse risky reads. Physical translation is a host query over captured page tables or a privileged backend operation, not a universal pointer cast. MMIO requires a declared safe access width/order and no-read-side-effect attribute.

**Transport:** polled UART first, then platform-provided network or a memory mailbox. Use fixed RX/TX buffers; parser has constant resource ceilings. A transport interrupt must not recursively invoke the stopped monitor.

**Sizing goals, not estimates of existing code:** baseline stub text+rodata 12–32 KiB, 8–32 KiB fixed RAM plus explicit per-core contexts/stacks; xstate/vector extensions and network stacks are separate selectable modules. Measure shipped byte counts in CI. A stub should not grow a trace database.

### 1.2 Linux ptrace backend

Native x86-64 host process using direct syscalls:

* `run` launches with a child-side `PTRACE_TRACEME`/exec handshake and `EXITKILL`. `attach <pid>` takes the thread-group leader PID of a process you have permission to debug. It requires `/proc/<pid>/task` and uses `PTRACE_SEIZE` + `PTRACE_INTERRUPT` without `EXITKILL`.
* Attach stops the leader first, then scans the task directory until a full pass finds no new TIDs. It checks group membership, waits for each thread and enables clone tracing on every stopped thread before reporting success. If acquisition fails (including a disappearing thread or a conflicting tracer), it releases the threads acquired so far. Retry after the group stabilizes. `info threads` lists the stopped TIDs.
* A clone event can describe a process or a thread. Even if the child stops first, Defogger parks it until the parent event identifies it. Only verified members of the thread group receive hardware breakpoints and perf descriptors. A private `fork` or `clone` copy has its inherited `INT3` bytes restored before release; bytes the application has changed are left alone.
* For separate thread groups, `kcmp(KCMP_VM)` checks whether memory is shared. If unavailable, Defogger checks native x86-64 `fork` or `clone` register arguments. A shared or indeterminate image (including `vfork`, or `clone3` without a successful comparison) stops the session for detach. This avoids releasing a process into shared patched code. It does not provide multi-process debugging or discover separate groups already sharing memory at initial attach.
* `detach`, `quit`, end of a command batch and stdin EOF restore owned breakpoints and detach an attached process. Each stopped thread receives its pending application signal subject to `handle ... pass|nopass`, even after thread selection changes. A broken output pipe runs the KFD signal cleanup first and defers CPU detach to the command boundary before exiting with status 141.
* If a child or breakpoint cannot be released, Defogger reports the error and retains the outstanding entries for `detach` or `quit` to retry. EOF ends the opportunity to retry; cleanup is best effort and an incomplete detach returns nonzero. Detach before replacing an attached session with `run` or another `attach`. `kill` remains explicit. Quitting a debugger-launched session retains `EXITKILL`.
* Use `wait4`/`waitid`-based explicit stop-state handling, `__WALL` where applicable, exec/clone/fork/exit event handling, and stable task-generation IDs. Preserve pending signals and group-stop semantics.
* Read `NT_PRSTATUS`, `NT_FPREGSET`/`NT_X86_XSTATE` with `GETREGSET`; optional hardware debug access is architecture-specific. Unavailable privileged control registers remain unavailable. Segment bases, vector upper lanes, flags validity, and xstate feature layout are described, not guessed.
* `process_vm_readv` for RAM spans with fallback to ptrace reads; handle page boundaries and partial reads. Read mappings from `/proc/<pid>/maps` and retain mapping generations. Do not equate an unreadable address with an unmapped one.
* Software breakpoints have original-byte ownership, overlap detection, stop-all during temporary restore/single-step/reinsert, PC normalization (`RIP-1` for the relevant `INT3` stop), code-version checks, and exact cleanup on detach. Do not subtract one for every `SIGTRAP`.
* Hardware break/watchpoints allocate real resources and enforce width/alignment/architecture semantics. Oversubscription returns a resource error or an explicitly requested slow fallback; never silently page-protect the target.
* Local launches and attaches use sparse thread storage up to Linux's 64-bit PID limit (96 MiB of virtual address space plus a 16 MiB TID index). Only initialized slots are scanned. The command engine maps the interactive table on live entry. Live contract and x64 diff commands map independent workspaces sized from their struct definitions and release them on return. Static analysis needs none of these mappings. The separate perf range-watchpoint descriptor pool remains bounded.
* An abrupt debugger failure can leave patched `INT3` bytes in a running process. Prefer hardware breakpoints when recovery after debugger failure is critical.

Run `python3 tests/defogger/test_attach_threads.py ./defogger` on Linux x86-64 to check these lifecycles against a private pthread fixture. Sapphire checks register and stack contracts, but cannot infer wait ordering, signal delivery or byte ownership from the syscall interface. The fixture checks observable results through Defogger stop reports, per-thread `TracerPid`, signal handlers and child exit status. A VAPOR model could additionally enumerate child-first and parent-first event orders, including failed waits and retries; the native test leaves scheduling to Linux.

This is a user-process debugger, **not** a kernel/MMIO/DMA observer. Native debugging of Windows/Darwin requires separate OS backends, even when ISA/ABI metadata is already understood.

### 1.3 Host core and state model

Every object has a stable trace-local ID and lifetime: machine, CPU/core, process/task, address space, module/code version, device, queue, dispatch, wave, synchronization object, clock, and capture source.

Canonical handles are integer IDs, never target or host pointers. An address is:

```text
Address = {space_id:u32, mapping_epoch:u32, value:u64}
Position = {trace_id, source_id:u32, source_seq:u64}
ViewCursor = {position, scope, before_or_after, snapshot_epoch}
```

Spaces distinguish CPU virtual, physical, guest physical, MMIO BAR, GPU virtual, LDS/shared, shader private/scratch, and captured object-relative memory. x86 segmented addresses retain selector, mode, and descriptor-generation context; linearized addresses are derived values. GPU wave IDs include dispatch/CU or equivalent placement identity plus reuse generation and lane masks.

State cells carry `{value, known_mask, availability, provenance, as_of_position}`. Register descriptors define aliases/overlap, bit width, lane shape, storage register, required CPU features, privilege, and access effects. SIMD/control/debug/GPU registers are not fixed-size `u64` slots. ABI roles are a separate layer over physical register IDs.

All front ends call the same methods: `targets`, `describe`, `stop`, `resume`, `step`, `read_regs`, `read_mem`, `break_add/remove`, `watch_add/remove`, `capture_config`, `query`, `seek`, `decode`, `contract_check`, `diff`. Responses include capability/evidence status; no UI-specific debugger logic.

### 1.4 Protocol recommendation: KDP native, RSP interoperable

**Choose both, with one semantic contract:**

* **KDP (Defogger Debug Protocol)** is the only native protocol used between Defogger components. Same event batches on wire and disk; multiplex low-latency control, asynchronous stop notifications, bulk memory, trace streaming, and description tables.
* **RSP client adapter** is an early priority. Connect to QEMU, OpenOCD, J-Link GDB Server, and gdbserver using their advertised features. This avoids reimplementing JTAG/SWD/vendor probe transports. Product compatibility depends on target/server capability, versions, and licenses.
* **RSP server/gateway** on the host later lets GDB/LLDB inspect a live Defogger target or recorded state. The tiny stub need not carry both parsers. An optional minimal RSP-only stub build can be useful on existing deployments, but is not the native streaming design.
* Do not claim a QEMU/OpenOCD peer speaks KDP. The host adapts it. Do not force GPU waves into RSP CPU-thread records or hide packet streams in console `O` packets.

RSP first subset: `qSupported`, packet-size negotiation, checksums/escaping/acks then no-ack if supported, `?`, `g/p`, `m`, `c/s` or `vCont`, `H`, thread enumeration, stop replies, `Z0/Z1/Z2/Z3/Z4` as available, `z`, detach, target XML via `qXfer:features:read`, and bounded memory-map queries. `g` can be a large or incomplete register block; preserve unavailable-register notation. Do not advertise packets not implemented. Binary memory reads and reverse `bs/bc` are negotiated extensions. Implement a bounded XML subset with no external entities or network resolution; allow only peer-provided feature includes with depth/byte limits. Unknown feature descriptions remain inspectable as raw registers.

LLDB's RSP extensions demonstrate discovery and performance needs [S3]; implement selected extensions for compatibility only, not a second implicit native API. Vendor discovery can use `qkdb.caps`, following GDB vendor-prefix rules, to advertise a **separate** KDP endpoint. Never silently switch framing on an established RSP byte stream.

#### KDP v1 framing

Fixed little-endian 40-byte header:

```text
magic[4]="KDP1", header_bytes:u16=40, major:u8=1, minor:u8,
type:u16, flags:u16, stream_id:u32, request_id:u64,
sequence:u64, payload_bytes:u32, crc32c:u32
```

CRC covers the header with checksum zeroed plus payload. Baseline CRC32C has a software implementation; optional host instructions must not change the result. UART framing adds COBS and a zero delimiter; reliable local/TCP streams use the length/header directly. Default control frame ≤4 KiB, negotiated bulk frame ≤1 MiB; small stubs negotiate much less. All lengths checked before addition/allocation. Unknown optional TLVs can be skipped; an unknown mandatory feature is an error.

Handshake: versions, target UUID/session generation, architecture/ABI/register schema, privilege, address spaces, safe-read ranges, byte order, maximum frame, stop mode, capture/replay evidence classes, breakpoint resources, and throughput/clock capabilities. Commands carry stop-generation tokens; stale register/memory responses cannot update a newer stop. Read requests may be pipelined; mutation/control requests have explicit per-target ordering.

At least separate streams for control, stop notifications, metadata, trace, and bulk data; reserve transmit budget for stop/control. Per-stream credits and sequences prevent a trace flood from delaying “stop.” Reliable links still need producer-loss events: transport delivery cannot repair an overwritten source ring. Optional lossy transport is deferred; a UART retry must never execute a non-idempotent resume twice. Cache the outcome of bounded recent control request IDs.

No built-in cryptography in v1. Default remote listeners are local Unix sockets/loopback. Remote use is through explicitly configured authenticated SSH/serial tunnels; exposing an unauthenticated debugger port publicly is not supported.

## 2. A unified event and trace model

### 2.1 Event envelope and payloads

One **logical** extensible schema, not one bloated fixed record. Batch headers provide defaults; columns encode optional fields.

```text
Event {
  schema_version, kind, evidence_flags,
  source_id, source_seq, local_tick, clock_id, clock_epoch,
  actor_id, address_space_id?, code_version_id?,
  provenance_id?, correlation_id?, causal_parent_refs[],
  payload
}
```

`source_seq` is strictly monotone within a source/session and gives exact local ordering. Reserve sequence ranges for dropped events or emit an explicit “unknown count” loss. An event ID is `(source_id, source_seq)`, not a timestamp or an ingestion counter.

Evidence flags include `observed`, `inferred`, `sampled`, `attempted`, `completed`, `retired`, `partial`, and `synthetic-debugger`. Unknown fields have presence/known masks. A CPU PC callback before execution is an attempt, not retirement. A GPU buffer submission is not evidence that every included packet executed.

| Kind | Required kind-specific data |
|---|---|
| `CPU_INSN` | PC/address, ISA+mode/code version, bytes reference, execution phase; optional architectural retirement ordinal, register delta, memory-effect references |
| `BRANCH` | From/to, taken/class, mode transition, source technology; optional call/return classification with confidence |
| `MEM_ACCESS` | Space/address, size, read/write/atomic, initiator/lane mask, access phase, optional before/after bytes and known masks, ordering attributes |
| `SYSCALL` | Entry/exit linkage, ABI+number, raw args/result, copied input/output memory blobs where captured, task and restart status |
| `SIGNAL/EXCEPTION` | Delivery/fault distinction, code, fault address, interrupted context, signal disposition/restart metadata where known |
| `INTERRUPT` | Assert/ack/entry/exit phase, vector/source/controller, destination core, causally linked handler interval if known |
| `MMIO` | Read/write, device+space+offset, width/byte enables, value, posted/completed/unknown status, observer/source |
| `DMA` | Descriptor/request/completion phase, source/destination spaces, span, engine, transfer ID; optional payload/hash |
| `PCIE_TLP` | Analyzer origin, request/completion ID, type, addresses/tags/byte enables, ordering attributes and captured payload |
| `COMMAND_PACKET` | Family (AMD PM4/Adreno/etc.), generation, engine/queue/submission, buffer+offset, raw payload blob, fetched/submitted/executed evidence |
| `GPU_WAVE` | Launch/end/suspend/resume, dispatch+wave-generation, CU/SIMD, shader code ID, workgroup/lane identities; only if observed |
| `SYNC` | Fence/semaphore/atomic/barrier phase, object generation, value, producer/consumer correlation, memory-order scope |
| `PERF_SAMPLE` | Counter ID, raw count, width, enabled/running durations, interval/sample period, CPU/device context, sampling skid/precision |
| `MAP/CODE/ENTITY` | Object lifetime changes, mapping add/remove/remap, code upload/version, process/core/queue definitions |
| `CLOCK_CAL/LOSS` | Clock correlations/epochs; lost range/reason/source coverage |
| `SNAPSHOT/INPUT/DEBUG_ACTION` | State blobs, nondeterministic input records, explicit debugger effects and configuration changes |

DMA, CPU memory access, PM4 `DMA_DATA`, and a PCIe request are related **observations at different layers**, not one event duplicated into a fake causal chain. Explicitly link them only when IDs/ranges/protocol evidence justify it.

### 2.2 Time, causality, and calibration

Clock descriptors include frequency/rational unit, bit width, epoch, monotonicity guarantee, and source. CPU TSC, kernel monotonic time, GPU timestamp, external analyzer time, QEMU virtual count, and logical retire count are different clocks.

Store raw ticks forever. `CLOCK_CAL` records correspondences with measurement intervals:

```text
{clock_a, epoch_a, tick_a, clock_b, epoch_b,
 tick_b_min, tick_b_max, calibration_method, validity_window}
```

Host model: piecewise affine `global_ns = floor((ticks - t0) * numerator / denominator) + ns0`, using bounded 128-bit intermediate integer arithmetic. Retain uncertainty intervals and residual error, not just a single fitted line. Handle wrap, clock reset, DVFS-dependent clocks, suspend/resume, and remote-link asymmetry as epoch/calibration changes. TSC invariance does not prove cross-core synchronization; test/calibrate rather than assume.

Passive calibration uses existing timestamp pairs or analyzer correlations. Adding GPU timestamp commands changes the command stream and is therefore a separately authorized capture method, never an automatic “inspection” action.

Events within overlapping uncertainty intervals are **not physically totally ordered**. Causal edges (queue order, fences, interrupt dispatch, submission/completion) can establish order independently of clocks. Display ties deterministically by IDs, labeled “display order,” not “actual order.” Never use approximate global time to deliver replay signals; replay uses logical positions and recorded scheduling.

Perfetto's timestamp clock IDs and `ClockSnapshot` graph are useful prior art [S10]. Keep explicit clock identities in Defogger exports; do not collapse uncalibrated clocks into falsely precise CPU nanoseconds.

### 2.3 On-disk format: KTR v1

**Files:** authoritative `session.ktr`; optional rebuildable `session.kidx`; content-addressed blobs can be inline or in an explicitly packaged `session.kblob`. Portable archival packaging must include all referenced binaries, captured source or source hashes, schemas, input logs, and baseline snapshots needed for the promised analysis/replay class. Never require mutable files at their original paths.

**File header:** fixed 128-byte little-endian record: magic/version, compatibility flags, header size, session/content identity, manifest pointer if finalized, writer schema, and integrity fields. No native pointers or host-size `usize`; captured payload endianness is stated separately. Reproducible normalization uses content IDs, with optional live-machine UUID/time metadata outside the canonical comparison hash.

**Append-only chunks:** initial 256 KiB–1 MiB uncompressed target size, adaptive by source/rate; snapshots/blobs can be segmented. Logical kinds:

```text
MANIFEST, DESCRIPTIONS, ENTITIES, STRINGS, CODE, PROVENANCE,
EVENT_COLUMNS, BLOB, PAGE_IMAGE, REG_IMAGE, NONDET_INPUT,
LOCAL_INDEX, SUMMARY, COMMIT_DIRECTORY, END
```

A fixed 96-byte chunk header:

```text
magic:u32, header_bytes:u16, kind:u16,
codec:u16, flags:u16, schema_id:u32,
source_id:u32, clock_id:u32, clock_epoch:u32, item_count:u32,
first_seq:u64, last_seq:u64, tick_min:u64, tick_max:u64,
stored_bytes:u64, raw_bytes:u64,
payload_crc32c:u32, header_crc32c:u32, chunk_id:u64
```

No global timestamp extrema are baked into authoritative source chunks because calibration can improve later. Directory indexes contain normalized-time bounds with calibration-version identity. Chunks are 8-byte aligned. A trailing fixed commit record repeats chunk ID/length and completion marker. Accept a chunk only after header, length, payload checksum, and trailer validate; an interrupted tail is ignored. Periodic directory commits permit crash recovery without rescanning the entire file. A clean final footer locates the last directory in O(1); after an unclean shutdown, tail-scan for validated directory records then scan only the remaining tail.

Unknown optional kinds can be skipped. Unsupported codecs on mandatory evidence chunks fail explicitly. All chunk-local dictionary/reset dependencies are declared so a random read does not require decoding the entire prefix.

**Encoding:** homogeneous column batches for hot kinds, presence bitmaps, local-ID dictionaries, delta/zigzag varints, XOR register deltas, PC base + signed delta/run encoding, and run-length encoding for repeated context. Random decode restart every 256–1,024 events, selected by benchmarks. Blob payloads remain byte-preserving. Architectural memory-write order must survive grouping: columns retain event IDs and effect ordinals.

**Compression roadmap:** codec 0 raw is mandatory; M2 uses delta/RLE/varints before any general compressor. Add a small assembly LZ4-block-compatible compressor/decompressor after profiling, with independent ≤64 KiB blocks and exact bounds validation. Compression is host-side, optional, and cannot block the target trap path. No zstd dependency or full protobuf runtime is necessary. Zstd import/export can be a later pure-assembly module, not an M0 promise.

Compression choice must not affect canonical event identity/results. No lossy compression for replay evidence. Indexes and summary caches can be dropped, not replay data.

### 2.4 Indexes and zoom complexity

`kidx` is a versioned immutable-segment index keyed by KTR content hash, schema hash, and calibration/index version:

* Per-source sequence/tick chunk directories, sparse restart offsets, sorted `(time, source, seq)` references.
* B+ trees or immutable sorted runs with sparse fanout tables for module-relative PC, provenance node, task/queue, event kind, and synchronization object. Delta-compressed posting lists; optional bitmaps for common predicates.
* Address history: `(space, mapping_epoch, page_number)` → sorted write/access posting lists plus per-page byte-range filters. A page-level filter can yield false positives, never false absence. Giant DMA ranges are stored as extent records in a range index, not expanded into billions of byte entries.
* Register history: actor/register-group checkpoint directory + sorted delta postings.
* Coverage/loss intervals participate in every negative query (“no write found” is not “no write occurred”).
* Append-only index segments plus a published root manifest; background merges are deterministic and never rewrite the source trace. No general SQL engine required.

**LOD pyramid:** one hierarchy per visible lane/category, with base time tiles and progressively 4× coarser bins. Each bin stores count, first/last positions, busy-union duration, interval-boundary carry information, min/max/sum counters with validity, event-kind density, loss/unknown coverage, and a bounded representative set. Long intervals are indexed at appropriate levels with boundary carry so work begun before the viewport is still visible. Density summaries are not substitutes for exact selection.

Find level from viewport duration/pixel width; query only visible lanes and O(pixels) summaries. Seek is O(log N); drawing is **O(log N + visible lanes × viewport width)**, not O(log N) for arbitrarily many results. Exact interval/event drilldown uses independent indexes. Avoid a 1e9-entry array of expanded event objects.

For orientation, 1e9 events at 12–32 bytes/event is 12–32 GB **before** arbitrary memory payloads and snapshots. At 1e9 instruction events/second even 12 bytes/event is 12 GB/s. Complete capture is a bandwidth problem, not an indexing trick. Use filtered/ring/sampled/branch-only modes explicitly, and publish event-rate, bytes/event, loss, capture overhead, and index-space measurements.

### 2.5 Snapshots and reverse state

A keyframe is more than GP registers:

```text
{consistent cut / per-actor positions,
 all available architectural state + known masks,
 address-space/mapping epochs, code versions,
 captured page directory, process/task lifecycle state,
 replay input-log cursor, scheduler state,
 emulator/device state reference if replay needs it,
 capture-completeness manifest}
```

Store full initial images for declared RAM regions, then immutable page blobs and page-version maps; zero runs/content dedup are safe optimizations. Hash match alone is not an excuse to merge distinct data without a collision policy. Self-modifying code creates a new code version. Dirty-page tracking is an optimization with declared observer effects; a snapshot obtained while cores/DMA continue is a fuzzy snapshot, not an exact replay checkpoint.

Two inverse mechanisms:

1. **State-history reconstruction:** prior keyframe + register/page/write deltas up to the requested point. If old values are captured, short reverse steps can apply undo deltas locally. Missing writes/unknown external memory writers invalidate exact memory reconstruction for those bytes.
2. **Replay reconstruction:** restore a true replay checkpoint and deterministically execute forward with recorded inputs/schedule. Kernel/device state must be replayed or virtualized; a RAM dump is not a machine snapshot.

Choose keyframes by target reconstruction work and storage budget, not simply “every millisecond.” Initial goal: ≤50 ms warm register reconstruction and bounded-page memory reconstruction for indexed traces; precise thresholds measured per evidence class. Replaying a million instructions can exceed that by orders of magnitude under ptrace.

### 2.6 Comparisons

| Prior art | Adopt | Do not assume |
|---|---|---|
| **WinDbg TTD** | Separate authoritative `.run` and rebuildable `.idx`; explicit logical positions, fragments/gaps, precomputation for fast queries [S8]. Defogger similarly separates KTR evidence from KIDX acceleration. | Public APIs/concepts are not a portable specification of every proprietary on-disk detail. Do not clone an undocumented format. Its single-process model is not a whole-device transaction model. |
| **Perfetto** | Streamable repeated protobuf `TracePacket`s, clock snapshots, interning, source sequences/loss handling, columnar query architecture [S9–S12]. Provide pure-assembly protobuf-wire export for a bounded set of slices, counters, flows, clocks, and metadata. | A Perfetto trace is not a CPU-memory replay log, and opening a huge trace in a trace processor can require ingestion/indexing. Its capture documentation explicitly optimizes write throughput, not lowest read latency. |
| **Pernosco** | Treat history as a database: “all writes,” “all calls,” “last producer,” source queries, precompute selected histories [S7]. | Instantaneous browsing does not mean zero precomputation, complete hardware visibility, or a tiny database. Materialize expensive indexes on demand and display readiness. |
| **Tracy** | Responsive linked CPU/GPU lanes, remote telemetry, scope/counter correlation and context-switch views [S13]. | Application instrumentation and GPU timestamp scopes are not instruction/wave execution evidence. |

## 3. Record/replay and reverse debugging: separate tiers

Expose capabilities as `navigate-history`, `reconstruct-state`, `replay-deterministic`, and `resume-live-from-state`; none implies the next. Offline reverse inspection must never reissue real network output, MMIO, GPU commands, or interrupts.

| Tier | Capture and prerequisites | What reverse means | Principal limits |
|---|---|---|---|
| A0: snapshots + single-step audit | One core/task, fixed RAM fixture, ptrace or emulator step; register snapshots and complete changed-memory evidence | Walk recorded exact states; undo with captured preimages or restore nearest keyframe | Extremely slow. PC+register snapshots alone miss memory; single-step does not reveal every memory access. |
| A1: QEMU instruction/memory observation | TCG instruction/memory plugin plus version-pinned QEMU backend | Indexed control-flow/history; exact state only with adequate snapshots/deltas or QEMU replay | Plugin instruction callback is before execution; faults/interrupts/last instruction need explicit completion handling. Memory callbacks cover successful operations, not all attempted accesses [S5]. |
| B: controlled QEMU replay | QEMU TCG `icount` record/replay, supported virtual devices, pinned machine/QEMU version, no passthrough | Restore VM snapshot and run forward to logical point; `bs/bc` when provided through RSP | Device/model/version restrictions; not KVM passthrough/GPU replay; instruction-count time is not hardware performance time [S4]. |
| C: rr-style native Linux | Per-model validated PMU ticks, scheduling/logging, syscall/input capture, nondeterministic-instruction handling, restricted shared memory | Restore controlled user-state checkpoint, inject recorded outcomes, run to logical position | Large engineering undertaking; scheduling perturbed; not all native concurrency/GPU/device access reproducible. |
| D: fork-based optimization | A working replay engine plus safe cooperative/injected fork support, or backend-owned VM snapshots | More replay checkpoints reduce seek distance | Forking the debugger does not snapshot the tracee. Forking the tracee alters the target and does not restore kernel/devices. |
| E: hardware branch history | LBR/PT/ETM/ETE or platform equivalents with capture permissions, code images, context tracking | Fast backward control-flow navigation; optional inputs to replay validation | Branches do not contain all registers, memory values, DMA effects, or external inputs; trace loss breaks reconstruction. |

### 3.1 Tier A: the honest reference path

Start exact history on **small deterministic fixtures**, not arbitrary native programs. For a test with a known private RAM range, stop after each instruction and compare/copy that entire range and architectural registers. This is slow but establishes a simple correctness oracle without trusting a half-written instruction semantic engine. Define fault steps separately from retirement and preserve partial effects of restartable/multi-access instructions where observable. Record context before and after system transitions as different event phases.

An assembly QEMU plugin is feasible as an ELF shared object exporting the QEMU plugin ABI (`qemu_plugin_version`, install routine, callbacks). It calls QEMU-provided functions by the host ABI and direct syscalls; it does not link libc or call GLib. A build may use an existing linker on assembly objects with no CRT/default libraries. QEMU itself remains an external emulator/test dependency, not a pure-assembly program. If “no C runtime anywhere in the executing host” is interpreted literally, QEMU cannot be used; retain this path as external research/CI interop and use the native fixture oracle instead.

Pin the QEMU plugin API version and struct layouts. If register APIs require a GLib-owned structure, avoid them initially rather than smuggling in a runtime dependency. A basic PC/memory plugin may emit partial history only; get exact architectural state from controlled checkpoints/replay or add a carefully bounded adapter. Do not claim that a memory callback supplies old write values; capture preimages separately or reconstruct from a complete baseline with complete writes. Host instrumentation must include code-version changes and object lifetimes.

TCG's pre-execution callbacks cannot prove architectural retirement simply because the next callback arrived; discontinuities/exceptions must be resolved using the pinned API/backend and state. If proof is unavailable, emit `attempted/unknown-completion`. Native CPU micro-op retirement is not directly observable from TCG.

### 3.2 rr-style native replay

Study rr before implementing an “easy syscall recorder” [S6]. Correctness requirements include:

* Capture exec environment, mappings, signal dispositions, task creation/exit, scheduling, syscall results **and pointed-to outputs**, restart behavior, asynchronous signal delivery, futex ordering, file identities/contents/offsets, and relevant vDSO paths.
* Virtualize replay-visible FD/PID identities and suppress external side effects. An output syscall may need argument verification without performing the actual output.
* Handle `RDTSC/RDTSCP`, random-number instructions, hardware transactions, CPU feature-dependent instructions, time reads, and external shared-memory writers, or reject the workload before claiming replayability.
* Initially one running tracee task at a time; log scheduling quanta. Record explicit restrictions on shared memory, io_uring, perf mappings, device buffers, GPU access, and untracked processes. A detected escape closes the replayable interval.
* PMU overflow has skid. Use a conservatively early interrupt, then calibrated stepping/breakpoint reconciliation using ticks + PC + context; loops can revisit the same PC. Validate counter semantics across interrupts, speculation, virtualization, and migration. A raw “instructions retired” count is not automatically deterministic.
* Every checkpoint interval has a state fingerprint and replay validation. First mismatch reports the interval and disables “exact” status; no forced continuation labeled deterministic.

**Zen4 is not ruled out:** current rr sources include AMD Zen4 identification [S6b]. That does not prove usable PMU permissions/counter semantics on this machine. Do not assume Intel PT exists on AMD, and do not conflate AMD IBS statistical samples with lossless instruction trace. PMU probing belongs in later opt-in tests on an idle/suitable machine, not this investigation.

Undo's software binary translation provides a useful contrast [S14]: it can observe sources rr cannot cheaply trap, but requires a substantial execution engine, changes code execution, and violates the desired minimal default footprint. Do not build a DBT engine as the first debugger milestone.

### 3.3 Snapshot + re-execute / fork

Use QEMU VM snapshots first because the emulator owns CPU, memory, and modeled device state. For native user processes, safe “checkpoint” means a compatible replay engine capable of restoring logical kernel-visible state, not just `memcpy`ing pages back.

An externally attached ptrace debugger cannot fork an arbitrary tracee with one harmless syscall. Injecting/cooperating with fork changes PID trees, signal/FD semantics, and potentially locks. Keep fork checkpoints opt-in and restricted; never present them as policy-compliant passive inspection. Avoid them entirely until basic replay works.

### 3.4 Hardware trace

LBR is a bounded branch history/sample facility, not arbitrary history. Intel PT and Arm ETM/ETE can reconstruct control flow with correct code images/context and complete capture; implementation requires packet decoding, synchronization recovery, CPU-mode/context switches, and explicit loss intervals. ETM/ETE availability and trace sink access are SoC/security-policy-specific.

magic-trace demonstrates useful ring-triggered control-flow visualization, but its documented implementation is Intel/Linux-specific and reports 2–10% overhead, not a universal zero-overhead trace [S15]. The current AMD host gets native ptrace plus opt-in supported PMU/LBR/IBS sampling later; PT work can proceed from captured fixtures on another machine.

**Recommended order:** M0 live inspection → M2 trace history → M3 exact tiny-fixture state history + QEMU replay → M6 controlled native replay experiments → M8 expanded PMU/hardware trace. Do not gate useful debugger releases on general native replay.

### 3.5 GPU and real-device replay boundaries

Record command buffers **at the relevant submission/code version**, descriptors, referenced immutable inputs, explicitly captured mutable buffers, synchronization outcomes, device/driver/firmware identities, and supported transaction observations. A command-buffer dump without its dependencies is not replayable.

Three distinct products:

1. Offline decoding and timeline analysis: safe, useful, broad.
2. Functional replay of a deliberately constrained dispatch in a model or isolated fresh device context: optional, explicitly side-effecting experimentation, not transparent time travel.
3. Exact replay of GPU races, caches, wave scheduling, PCIe traffic, and physical timing: unavailable without suitable hardware/model capture; do not promise it.

SPIR-V is an intermediate execution representation; driver translation must supply additional provenance to map native GPU instructions back through it. A SPIR-V decoder does not confer native GPU single-step or wave register access.

## 4. Differential debugging

Differential debugging compares **declared semantic observations**, not equal PCs, wall-clock times, or physical registers.

### 4.1 Provenance required

Propose a versioned `.defogger` sidecar, optional read-only embedded section later:

```text
build_content_hash, assembler_version/options, target ISA/ABI/GPU,
source content IDs + normalized relative paths,
module/region/template instance IDs,
source span + stable construct ID + expansion child ordinal,
post-layout address ranges / ELF section+offset,
symbol/alias relationships, contract IDs + feature requirements,
shader IR op → emitted native instruction ranges,
optional explicit user semantic anchors.
```

Generate it **after** relaxation, GC, import selection, frame lowering, and shader lowering. A source line can emit zero, one, or many instructions; a template can instantiate multiple times. Distinguish the definition site, instantiation site, and include chain. Keep a provenance DAG rather than a single line number. Verify executable hash and load bias; wrong/stale source must be visibly rejected.

M0 imports `--list`/`--map` locations conservatively, with binary hashes and module+line identity. Native disassembly reads actual bytes. Later `.defogger` removes text parsing fragility; no assumption that a current `--map` already encodes all these fields.

For generated PM4, source origin has two meanings: the instruction that wrote a command buffer, and the higher-level submit/draw intent. Capture writer PC + buffer span/version where available; add explicit origin records only in an authorized instrumented build. A GPU fetch address does not on its own reveal the CPU source line that authored it.

### 4.2 Alignment algorithm

1. Declare comparison boundaries, input identity, normalization rules, expected nondeterminism, and observation maps. Distinct architecture-specific source branches need explicit equivalence groups if they do not share stable logical construct identities.
2. Build anchor sequences from `(semantic_anchor/contract_ID, dynamic_call_path, invocation_ordinal, task_role)` plus syscall/sync boundaries. Resolve recursion and loop iterations through invocation context, not only line count.
3. Partition at unique shared anchors. Use bounded-window patience/LCS-style alignment or bounded edit distance within partitions; impose memory/work limits and report unmatched regions. Do not run O(N²) dynamic programming on billion-event traces.
4. Normalize addresses using matched allocation/mapping identities + offsets, handles by lifecycle correspondence, ABI args/results by explicit observation maps, and endianness by declared value type. Do not compare raw stack addresses or FD numbers.
5. Compare available output bytes/register roles, contract-preserved state, normalized syscall effects, queue dependencies, and synchronization relations at aligned anchors. For floating point, exact bits are default; explicit per-field tolerances or ULP rules are opt-in and recorded. Preserve NaN/undefined-bit policies.
6. Use rolling fingerprints only to narrow candidate intervals; verify mismatch/equality by exact captured observations before declaring a result.
7. Drill into the earliest mismatching aligned interval. Use source-expansion maps to compare disassembly side by side, not a forced instruction-for-instruction “lockstep.”

Output: first **observed** divergence, last agreed anchor, before/after states, alignment confidence, missing evidence, and causally related events. “First cause” requires dataflow evidence; do not equate earliest visible mismatch with root cause. Binary-searching mismatch positions is only safe when comparing monotone prefix fingerprints or fully validated interval digests; values can diverge and reconverge.

### 4.3 RDNA2 versus RDNA3

Align by shader/IR semantic node, dispatch dimensions, logical workgroup/work-item, buffer bindings, contract/phase boundaries, and fence dependency graph. Match packet **intent** (bind, dispatch, barrier, transfer), not opcode number or register address; both can change by generation. Hardware CU/wave placement and occupancy are comparison dimensions, not universal identity keys.

Wave32 versus wave64, divergent execution masks, different instruction selection, and scheduling require logical lane/work-item mapping. RDNA2/3 may use different physical allocations for identical outputs. Compare functional outputs separately from performance distributions; counters with different definitions cannot be directly subtracted.

### 4.4 Acceptance fixtures

Same portable sum on x86-64/AArch64; architecture-specific equivalents with explicit anchors; recursion/repeated lines; ASLR/FD-renumbered equal runs; differing syscall output; transient divergence followed by reconvergence; RDNA2/RDNA3 synthetic dispatch packet traces; missing wave events; mismatch inside a contract; address reuse and self-modifying code. Expected result must include uncertainty, not merely a pass/fail bit.

## 5. Runtime contract integration

Runtime checks complement static proofs; they do not rebrand finite observations as universal proofs.

### 5.1 Data exchange with `advise`

Use a shared, versioned contract record: stable function/entry/exit IDs, GP/vector/flag bit-range inputs/outputs/clobbers, stack_max/net semantics, noreturn, CPU tier requirements, direct-call links, analysis coverage/unknown effects, and code hash. Export static results as `proven/refuted/unproven` with explanation and source references. Runtime status is separately `observed-ok/violation/inconclusive/not-observed`.

Do not silently expand the current language into arbitrary pre/postconditions. Optional value predicates and buffer assertions belong in Defogger scripts or a separately specified future extension.

### 5.2 Entry/exit checking

For each activation:

1. At entry, save only protected register/flag **bit ranges** plus normalized stack baseline and task/call context. Outputs ∪ clobbers are permitted to change; all other covered architectural state must be preserved under the declared contract. Respect aliases such as EAX/RAX, XMM/YMM overlap, and AArch64 ABI partial-vector preservation.
2. Track recursion, tail calls, aliases, exceptions, and multiple returns using per-task activation records. Tail transfer is a boundary only where metadata defines one; do not patch an assumed return address to run a helper.
3. At each legitimate exit, compare protected ranges and `stack_net`, masking architecturally undefined flags and explicitly modeled asynchronous effects. Entry/exit snapshots can find changed-on-exit clobbers; a temporary modification restored before exit is not necessarily a violation.
4. On unwind/longjmp/unknown indirect flow, close records as inconclusive unless a matching unwind model exists. Signals/interrupts need nested context, not attribution of handler changes to the interrupted routine.
5. Report CPU tier mismatch at entry from validated target capabilities; never execute a forbidden instruction merely to “check” the tier.

Entry/exit breakpoints are workable for a small selected set. Return addresses may be shared by recursive calls/threads, and hardware slots are scarce; software traps need ownership/refcounts and task filters. Prefer known return-instruction sites or callsite metadata with explicit phase semantics. Checks should occur at the same architectural boundary used by the static proof.

**Stack semantics require exact agreement with `advise`:** distinguish SP displacement, outgoing-call return-address cost, explicit locals, red-zone memory, and callee stack composition. On x86 a call pushes a return address; AArch64 BL does not. Export the analyzer's normalized entry/exit model rather than inventing a cross-arch “SP difference” convention. Include tests that pin the expected 8-byte x86 call accounting and ABI red-zone behavior.

### 5.3 Stack_max and definedness limits

Entry/exit stops **cannot** establish peak stack depth. Options:

* Full instruction/SP history using matched stack-effect semantics: exact peak where complete.
* Periodic SP samples: a lower bound only; display “peak ≥ X.”
* Guard page/watchpoint near a boundary: detects some excursions with significant observer effects, not exact high-water measurement.
* Canary painting: intrusive writes, can miss reserved-but-unwritten stack, and changes program memory; never automatic.

Track minimum SP and separately deepest observed stack memory access, where semantics require it. Dynamic realignment, stack switching, red-zone use, tail calls, interrupts, and unknown instructions can invalidate simple arithmetic.

`inputs` means valid incoming architectural dataflow, not “register contains a nonzero number.” Output definedness, use-before-definition, and clobbered-value consumption require decoded per-instruction read/write semantics plus dynamic knownness propagation, or static proof support. Snapshots can compare preservation and value assertions but cannot prove definedness. Mark unsupported paths inconclusive, matching `advise`.

### 5.4 Lowest-overhead deployment

Preferred order: static proof display → offline checking from already available complete trace → selected entry/exit checkpoints → selected live breakpoints → full stepping only for a tiny region. Sampling cannot become an exact validator through UI wording. Never add contract traps or target logging to normal assembled code implicitly.

An offline violation includes activation ID, offending register bits/stack offset, expected preservation, observed old/new values, evidence coverage, and source-machine instruction if known. No additional target overhead is incurred by post-processing a pre-existing trace; acquiring that trace still has a cost.

## 6. Declarative hardware descriptions: descriptions are Sapphire data

### 6.1 Recommendation

Start with **KHD v1: ordinary Sapphire `.asm` files emitting typed, self-relative records**, with a shared `tools/defogger/desc/schema.asm` and an assembly validator/packer. No new parser in the assembler, no executable device scripts in the decoder, and no XML/YAML runtime dependency. Existing `struct`, `enum`, constants, assertions, imports, parameterized regions, and explicit data emission are sufficient.

Human-friendly `device/register/packet/encoding` sugar can be specified later as mechanical lowering to the same records, but is not required for bootstrap. Keep numeric constants reusable by existing emitter modules; do not create an inconsistent second `PM4_*` universe.

### 6.2 Record families

* `Device`: vendor/device/revision/firmware match sets, description version, provenance/license ID.
* `Space`: addressable-unit width, byte order, relative base, resource binding, privilege, safe-read policy, coherence and volatility.
* `Register`: space, offset/stride/count/bank selector, width, access rights, read/write effects (`none`, clear-on-read, FIFO-pop, W1C, latch), reset value+known mask, fields.
* `Field/Enum`: lsb/width, signedness/scaling, enum table, valid chip variants, reserved/undefined policy.
* `Packet`: discriminator mask/value, engine/generation selector, length expression, fields, nested-stream references, semantic tags.
* `Protocol`: bounded deterministic automaton over captured event fields, states/transitions, guards, correlations. It checks observed traces; it does not issue MMIO.
* `Encoding`: ISA/mode/feature selector, byte-order/token/prefix rules, mask/value operands, display template, optional effect record. ISA semantics and register aliases are a separate required layer for emulation/contract dataflow.

Expressions are a bounded non-Turing-complete VM: constants, captured-field loads, bit extract, checked arithmetic, variant selection, bounded array lengths, and table references. No unbounded loops, host pointers, target reads, writes, or arbitrary calls. Packet recursion has explicit nesting and byte-count limits.

### 6.3 Concrete ordinary-Sapphire syntax

The following is an illustrative **table layout using existing source syntax**, with schema-local record sizes. It is not a claim that Defogger modules already exist. Offsets in records are relative to `description`; fields deliberately use fixed integers rather than host pointers.

```asm
bits 64
org 0

enum Kind
    REGISTER
    FIELD
    ENUM_VALUE
    PACKET
    PROTOCOL_EDGE
    ENCODING
end

struct RegRec
    name:      u32
    space:     u16
    width:     u16
    offset:    u64
    flags:     u32
    field_n:   u32
    fields:    u32
    reserved:  u32
end
assert RegRec.SIZE == 32

// FieldRec: name:u32, lsb:u8, width:u8, flags:u16,
//           enum_count:u32, enum_offset:u32
// EnumRec:  value:u64, name:u32, reserved:u32
READ_SAFE       = 1
READ_ONLY       = 2
READ_CLEAR      = 4
ACCESS_DENIED   = 8
SPACE_MMIO      = 1

description:
    byte "KHD1"
    word 1, 0
    dword description_end - description
    dword 6                         // number of directory entries
    dword directory - description

directory:
    dword Kind.REGISTER, 1, registers - description, RegRec.SIZE
    dword Kind.FIELD, 2, fields - description, 16
    dword Kind.ENUM_VALUE, 2, state_enum - description, 16
    dword Kind.PACKET, 1, packets - description, 24
    dword Kind.PROTOCOL_EDGE, 1, edges - description, 24
    dword Kind.ENCODING, 1, encodings - description, 24

// Synthetic test device; not an asserted AMD/Adreno register map.
registers:
    dword s_status - description
    word SPACE_MMIO, 32
    qword 0x100
    dword READ_SAFE | READ_ONLY, 2, fields - description, 0

fields:
    dword s_busy - description
    byte 0, 1
    word 0
    dword 0, 0
    dword s_state - description
    byte 4, 2
    word 0
    dword 2, state_enum - description

state_enum:
    qword 0
    dword s_idle - description, 0
    qword 1
    dword s_run - description, 0

// PacketRec: name, mask, value, length-expression, fields, flags.
// For this schema ExprOp is (op:u8, arg:u8, aux:u16, imm:u32).
// HDR32 pushes raw header; EXTRACT uses arg=lsb, aux=width;
// END consumes the single result. Values below define KHD v1 op IDs.
HDR32 = 1
EXTRACT = 2
CONST = 3
ADD = 4
END_EXPR = 0

packets:
    dword s_pkt3 - description, 0xc0000000, 0xc0000000
    dword pkt3_length - description, 0, 0
pkt3_length:
    byte HDR32, 0
    word 0
    dword 0
    byte EXTRACT, 16
    word 14
    dword 0
    byte CONST, 0
    word 0
    dword 2
    byte ADD, 0
    word 0
    dword 0
    byte END_EXPR, 0
    word 0
    dword 0

// ProtocolEdge: from-state, event-tag, correlation-field,
//               guard-expression, to-state, flags.
// Test protocol: a submit transitions idle(0) -> submitted(1).
edges:
    dword 0, 10, 1, always_true - description, 1, 0
always_true:
    byte CONST, 0
    word 0
    dword 1
    byte END_EXPR, 0
    word 0
    dword 0

// EncodingRec: ISA ID, bits, mask, value, display, effects.
// AArch64 NOP is a simple fixed-width demonstration, not an ISA DSL.
encodings:
    dword 2, 32, 0xffffffff, 0xd503201f, s_nop - description, 0

s_status: byte "STATUS", 0
s_busy:   byte "BUSY", 0
s_state:  byte "STATE", 0
s_idle:   byte "IDLE", 0
s_run:    byte "RUN", 0
s_pkt3:   byte "AMD_TYPE3", 0
s_nop:    byte "nop", 0
description_end:
```

The generic AMD type-3 length expression above produces **total dwords = count+2** for ordinary packets. The actual AMD table must special-case the header-only NOP (`count=0x3fff`, NOP opcode), validate opcode/engine/generation-specific minimum sizes, and enforce buffer bounds. Existing `std/gpu/amd/pm4_regs.asm` documents this exception. A decoder must not follow an indirect buffer without a captured address-space/mapping version, size bound, recursion/cycle budget, and availability check.

The synthetic MMIO example does not encourage reading unknown registers. An unknown register is denied by default; `READ_SAFE` must be supported by authoritative device documentation or an explicit user override, whose effect is recorded.

### 6.4 Compilation and lookup

Build a raw descriptor with Sapphire; `defogger desc check/pack` (assembly implementation) validates:

* Offsets/sizes/count arithmetic, strings, field overlap, enum widths, address units, bank/array bounds, and access-policy completeness.
* Variant overlap/priority, ambiguous packet masks, deterministic automaton transitions, expression stack/step bounds, and nested-stream cycles.
* ISA prefix/token decision tables and explicit fallback for unknown encodings; mask/value tables alone are insufficient for x86's variable-length prefix/addressing rules.

Packer produces sorted register interval/radix tables, per-engine opcode dispatch, field/enum arrays, string pool, and bounded bytecode. The packed file hash goes into trace metadata. Baseline build always retains and can validate the original declarative input; decoder never executes bytes from a description as host code.

### 6.5 Prior-art selection

* **SLEIGH:** borrow explicit context/token rules, operand extraction, display/semantics separation, and generated decision tables [S16]. Do not attempt full SLEIGH/p-code compatibility in M0 or call a mask table an emulator.
* **Mesa rnndb / envytools:** borrow domains, register arrays, bitsets/enums, chip-variant inheritance, symbolic ↔ numeric translation [S17]. Existing descriptions are valuable import material, with upstream license/attribution retained.
* **SystemRDL:** borrow precise access/reset/side-effect semantics and one source generating several views [S18].
* **IP-XACT:** useful exchange metadata for blocks, memory maps, buses, and variants; too broad as the runtime representation [S19].
* **CMSIS-SVD:** good embedded register/field/enumeration/address-unit model and explicit access side effects [S20].
* **Kaitai Struct:** borrow dependent lengths, substreams, bitfields, validation, and expression ideas [S21]. Full YAML compiler/runtime or generated C++ classes are contrary to the implementation constraint.

Offline importers can eventually translate well-defined subsets of XML/KSY into ordinary KHD assembly. They must report unsupported semantics, never silently flatten side-effect/variant information. An optional external conversion tool is an authoring aid, not a required shipped dependency; the canonical descriptions must build with Sapphire alone.

## 7. Scripting and automation

### 7.1 Kscript: bounded postfix expressions + commands

Choose a small Forth-inspired, **non-self-modifying** stack VM, not full ANS Forth or Lua. Forth's postfix data stack is straightforward in assembly [S22], but unrestricted dictionary mutation, target-memory words, and arbitrary execution do not fit safe conditional traps.

Two related profiles:

* **Predicate VM:** typed, side-effect-free, terminating; initially ≤256 bytecodes, ≤32 stack cells, bounded memory reads (default none), no loops/calls/IO/allocation. Inputs are a stop/event snapshot. Returns `true/false/unknown/error`. Unknown memory cannot silently become false; live breakpoints default to stopping on unknown/error.
* **Host automation VM:** same expression words plus bounded definitions, explicitly bounded iteration, trace queries, assertions, command invocation, and deterministic text/JSON output. No wall clock, random, network, shell execution, target writes, or hidden target function calls.

Cells carry integer/value kind and validity; `u64` wraps modulo 2^64, signed operations have explicit `s` words, pointer arithmetic preserves address-space/epoch identity, and division by zero is a structured error. Text is immutable UTF-8 bytes with bounded storage; no GC. Per-command arenas are caller-owned/resettable. Fixed instruction/query-result/output budgets make runaway scripts cancellable.

Supported primitives: literals, strings, `dup/drop/swap`, `+ - & | ^ << >>`, `= != <u <s`, `and/or/not`, register/event-field access, typed `mem8/16/32/64` over authorized/captured memory, `known?`, `assert`, `emit`, source/symbol/address constructors, and query iterators.

### 7.2 Proposed syntax samples

These are a proposed Defogger command language, not existing Sapphire directives. Braces contain postfix expressions; multiword commands are parsed by the command dispatcher.

```text
# Live inspection: no inferior expression evaluation.
b copy_loop if { reg.rcx 0x100 >u reg.rdi 15 & 0 != and }
watch write { sym("result") } size 8
p { reg.rax 0xff & }
assert { reg.rsp 15 & 8 = } "SysV function-entry stack alignment"

# Trace query: yield captured command packets, never dereference live GPU memory.
open "dispatch.ktr"
each (events kind COMMAND_PACKET queue 3 limit 1000) {
    packet.decode emit
}
assert { losses.count 0 = } "capture incomplete"

# Named deterministic predicate; compiler verifies ( -- bool ) effect.
: bad_return ( -- bool ) { reg.rax 0 != }
on contract.exit("sum") if { bad_return } {
    regs emit
    contract.report emit
}

# Cross-architecture regression.
diff "sum-x64.ktr" "sum-a64.ktr" align contracts map "sum.kmap"
assert { diff.unmatched 0 = } "alignment incomplete"
assert { diff.observed_divergences 0 = } "different result"

# Recorded-memory regression at a stable anchor.
seek anchor("sum.done", 4)
assert { mem64(sym("result")) 55 = } "wrong sum"
```

For repeatable CI, scripts identify target artifacts by content hash, not process IDs. A script error includes source span, VM stack, event cursor, and stable exit status. Query iteration order is explicit (`source`, `causal`, or normalized-time-with-ties); host worker scheduling never determines order.

### 7.3 Conditional trap acceleration

First interpret verified predicates on the **host** at stops. Then let a KDP stub run the strict predicate profile on its saved context to suppress irrelevant stop notifications. This saves transport round trips, **not** the hardware/software trap itself, which can still be expensive.

Do not compile user conditions into the inferior's code or allocate executable target pages. A future host/stub-owned native predicate compiler may improve throughput, but must be optional, W^X, resource-bounded, side-effect free, and checked against the interpreter. A host JIT cannot make ptrace breakpoints cheap; it only reduces condition-evaluation cost. No native JIT in initial milestones.

Trace assertions can use the same verified predicate program over columns; push simple comparisons into indexes/batch scans. Keep scripting separate from the decoder-expression VM: shared arithmetic implementation is fine, but decoder descriptions must never acquire execution-control authority.

## 8. Interaction and responsiveness

### 8.1 Terse command vocabulary

| Command | Meaning |
|---|---|
| `run FILE`, `attach PID`, `target rsp URI`, `target kdp URI` | Explicit target selection; capability/effect summary |
| `c`, `si [N]`, `ni`, `finish`, `stop`, `detach` | Familiar continue/instruction step/step-over/function-exit controls; next/finish require reliable metadata or report unsupported |
| `b LOCATION [if {...}]`, `hb LOCATION`, `bl`, `bd ID` | Software/explicit hardware breakpoint management |
| `watch read|write|access ADDRESS size N` | Watchpoint with reported resource usage/precision |
| `regs [GROUP]`, `p {...}`, `x ADDRESS LEN [hex|u32|f32|raw]` | Register/expression/memory reads; spaces explicit where ambiguous |
| `u [ADDRESS]`, `src [LOCATION]`, `bt`, `threads`, `core N` | Disassembly/provenance/stack/task selection |
| `spaces`, `map [ADDRESS]`, `phys ADDRESS` | Address spaces/mappings/translation only if evidence permits |
| `packet POSITION [symbolic|bits|raw]`, `device ID`, `wave ID` | Device/packet/wave inspection with availability labels |
| `trace on PROFILE`, `trace off`, `save FILE` | Explicit capture plan with cost/coverage/loss policy |
| `open FILE`, `seek POSITION`, `rsi`, `rc`, `lastwrite ADDRESS` | Offline/replay history; visible mode, never silently controls the old live target |
| `tl RANGE`, `counter NAME`, `find QUERY` | Timeline, counter, indexed query |
| `contract [FUNCTION]`, `check CONTRACT`, `diff A B` | Static/runtime contracts and differential views |
| `source SCRIPT`, `assert {...}`, `caps`, `effects`, `help` | Automation, capability/effect explanation |

`ni`, `finish`, and `bt` are not license to execute hidden functions or guess stack frames. Use call/return metadata, frame records, or validated unwinding; otherwise expose raw stack and say unknown. Architectural instruction step is not universally “one packet” or “one GPU lane instruction.”

### 8.2 Views

* **Disassembly + provenance:** actual bytes, ISA/mode, original line/expansion/instance, symbols, current code version, executed path, source mismatch badge.
* **Registers:** GP/SIMD lanes/flags/control/debug/hardware groups, changed bits, alias highlights, unknown/privilege/read-effect badges.
* **Memory:** address-space+mapping epoch, typed/raw view, last writer, snapshot time, partial byte validity, CPU↔GPU mapping relation.
* **Packet inspector:** raw dwords alongside symbolic fields, generation/engine, byte/bit highlights, nested indirect-buffer links, submitted vs executed state.
* **Timeline:** CPU core/task lanes; GPU dispatch/wave lanes when captured; queues, IRQs, syscalls, DMA, fences, and causal arrows. Show clock uncertainty and capture gaps.
* **Performance:** raw/multiplex-adjusted counter values, cache/stall/occupancy/latency definitions, denominators, precision, attribution, and supported generation. Derived values carry units and observation interval.
* **Contracts:** static proof separate from runtime evidence, preserved/clobbered bits, stack bound and observed lower/exact peak, counterexample activation.
* **Differential:** linked cursors, anchor confidence, normalized outputs, differing instructions/packets, unmatched regions.

Cross-view selection is one immutable cursor ID. Multiple views never race to “current state” via independent live reads. Running-target views are stale/streaming snapshots with timestamps, not falsely coherent live state.

### 8.3 Budgets and data structures

The owner's “<16 ms for any navigation on 1e9 events” is an excellent **warm interaction target**, not a physically achievable universal guarantee for cold disk reads, unindexed queries, remote latency, or replay.

| Operation / condition | Initial acceptance target on declared Zen4/NVMe benchmark |
|---|---|
| Echo key / change selection using cached data | <4 ms p95 processing; no blocking target I/O |
| Pan/zoom warmed indexed timeline, ≤32 visible lanes, ≤1920 columns, 1e9 events | <16 ms p95 command-to-frame preparation, <33 ms p99; separate compositor presentation time |
| Seek by event ID/source sequence with directory resident | <2 ms index lookup; warm small-state display <16 ms |
| Read next known trace page / disassembly block | ≤16 ms warm target; cold completion asynchronous |
| Cold indexed random read / uncached decoding | Immediate placeholder <16 ms; completion measured separately, initial target <100 ms on local NVMe for small requests |
| Large search, first index build, replay seek | Progress and cancellation within 16 ms; no false fixed completion deadline |
| Native stopped-target `regs`/small RAM read | Benchmark local syscall/transport latency separately; target <5 ms warm where OS permits |
| Remote stop/step or UART transfer | RTT + target work + bytes/baud; display prediction, not a local-only promise |

Implementation:

* Memory-map only index windows and bounded data windows; prefault/pin a small hot directory/LOD cache if permitted. Hard RSS budgets (initial host goal 256 MiB baseline + configurable 256–512 MiB cache; index build has a separate explicit budget).
* Sorted immutable arrays/B+ trees, small descriptor tables, two-level block caches, actor/register delta indexes, address history indexes, and LOD pyramid described above.
* Query jobs are bounded and cancelable; stale jobs publish only if their cursor generation still matches. Main UI thread never waits for disk, ptrace, decompression of an entire trace, or an external peer.
* Native workers may decode/build independent chunks, but deterministic merge/order and preallocated work queues keep results reproducible. A single-thread analysis mode remains available for debugging the debugger.
* TUI uses raw terminal syscalls, ANSI capabilities and dirty-cell updates. Avoid repainting millions of characters or formatting offscreen events. Recover terminal state on ordinary exit/signals where possible.
* Optional Wayland GUI uses `std/os/wayland.asm`, software-rendered SHM buffers and a small glyph atlas, dirty rectangles, explicit frame callbacks, and no GPU device dependency. This isolates debugger rendering from the GPU being debugged. A GUI is **not** launched or tested during this investigation.

Benchmarks report p50/p95/p99, cold/warm states, trace/index sizes, visible lanes, cache cap, source evidence class, and bytes read. “1e9 events” must be an actual generated/read dataset with varied addresses/times and long spans, not just a header declaring a billion rows. Include adversarial concentrated timestamps and high-cardinality lanes to expose accidental O(N) navigation.

## 9. Code organization, build, and tests

### 9.1 Proposed layout

Choose **`tools/defogger/`**, consistent with `tools/sapphire_fuzz/`; output binary can remain root `defogger` without colliding with a source directory.

```text
tools/defogger/
  main.asm                    # host composition / ELF entry
  api/{target,event,query}.asm # zero-byte structs, IDs, contracts
  core/{session,state,cursor,capability,effects}.asm
  platform/
    linux/{sys,files,terminal,workers,clock}.asm
    bare/{memory,storage}.asm  # optional host-side standalone composition
    win32/                    # future host platform; not an implied M0 feature
  target/
    linux/{ptrace,tasks,breakpoints,memory,xstate}.asm
    linux/abi/{ptrace_x64,ptrace_a64,perf}.asm
    rsp/{client,server,packets,xml}.asm
    kdp/{client,frame,credits}.asm
    windows/                  # future target OS implementation
    darwin/                   # future target OS implementation
  arch/
    x86/{regs,decode,effects,modes}.asm
    a64/{regs,decode,effects}.asm
    gpu/{rdna,adreno,spirv,shader_ir}.asm
    abi/{sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64}.asm
  trace/{writer,reader,columns,blob,snapshot,index,postings,lod,crc,lz4}.asm
  capture/{ptrace_audit,perf,import,ring}.asm
  replay/{controller,inputs,verify,qemu,native_linux}.asm
  decode/{tables,packet,register,protocol,expr}.asm
  desc/{schema,check,pack}.asm
  descriptions/{amd_rdna2,amd_rdna3,adreno_a7xx,pc,arm}.asm
  provenance/{listing,sidecar,resolve}.asm
  contract/{metadata,activation,check,dataflow}.asm
  script/{lexer,compile,verify,vm,words}.asm
  diff/{anchors,align,normalize,compare}.asm
  ui/{commands,model,tui,wayland,widgets,font}.asm
  stub/
    common/{dispatch,frame,conditions,ring}.asm
    x86_64/{entry,traps,debug,state}.asm
    aarch64/{entry,exceptions,debug,state}.asm
    board/{pc_uart,qemu_virt_uart}.asm
  adapters/qemu/{plugin_abi,plugin}.asm
  build.mk
tests/defogger/
  fixtures/{cpu,contracts,packets,protocols,traces,scripts,bare}
  golden/                     # small reviewed canonical source/binary expectations
  test_{core,ptrace,rsp,trace,decode,script,replay,diff,bare}.sh
  bench_navigation.sh
docs/defogger/{architecture,protocol,trace,descriptions,commands}.md
src/debug_info.asm            # future narrow assembler metadata export
```

Not every listed file needs to exist at M0; create modules at their delivery milestone. Common stub protocol code should reuse the bounded KDP schema/parser primitives, with explicit `emit` composition; do not link host trace/UI modules into stubs.

### 9.2 Module rules

* `api/` has definitions only; no runtime emissions.
* Pure modules receive caller-owned arenas/buffers and return value+status or raw platform errors by documented convention. Every exported routine has Sapphire contracts and a maximum scratch/stack bound.
* Host architecture code is selected with `if_arch` and existing ABI import conventions. Target ISA decoding is **data selection**, not `if_arch`: an x86-64 host must decode AArch64 and GPUs in the same process.
* Front ends depend on command/view APIs, never ptrace/device internals. Capture does not call UI. Replay never owns a live-device handle by accident.
* Schemas/IDs are centrally reviewed; descriptions and per-ISA tables are independently implementable. Avoid editing a monolithic `main.asm` for every field/table addition.
* Do not move all assembler internals into Defogger. Extract stable shared tables through a narrow reviewed boundary; preserve assembler self-host determinism.

### 9.3 Makefile integration

The root `Makefile` includes `tools/defogger/build.mk` directly (`DEFOGGER_BIN ?= defogger`, `SAPPHIRE ?= ./sapphire`):

```sh
make defogger           # Build freestanding x86-64 defogger binary (tools/defogger/main.asm)
make advise-defogger    # Run sapphire check --target sysv_x64 --contracts on tools/defogger/main.asm
make test-defogger      # Run all 29 Defogger suites via tools/run_suites.py --tier defogger (incl. 37-entry check gate)
make clean-defogger     # Remove defogger binary and build/defogger/defogger.d
make check-full         # Full repo pre-push gate including advise-defogger and all 29 Defogger suites
```

`tools/defogger/build.mk` assembles `tools/defogger/main.asm` with `sapphire build --target sysv_x64 --deps build/defogger/defogger.d -o defogger` using the native self-hosted `./sapphire` (built for `HOST_ABI` by `make sapphire`). Standalone subsystem drivers, stub images, and the QEMU TCG plugin (`--emit obj`) are built and contract-checked by `tests/defogger/test_advise_gate.sh` and their respective `tests/defogger/test_*.sh` suites. The unified `defogger` CLI accepts `-h`/`--help`, `-g`/`--defogger <FILE>`, `-d`/`--source-dir <DIR>`, `-m`/`--map <FILE>`, `-l`/`--list <FILE>`, `-x`/`--script <FILE>`, and `-e`/`--command <CMD>`.

All shipped executables use direct W^X ELF64 emission (`std/abi/elf64.asm`) with no `PT_INTERP`, no `DT_NEEDED`, and no libc/CRT dependency. Tests write scratch files under `build/defogger/` with EXIT cleanup.

### 9.4 Tests and safety gates

**Unit/golden:** endian/varint/CRC framing, partial frames, escaping/COBS, register aliases, address epochs, loss semantics, unknown values, decoder truncation, packet lengths/indirect cycles, KHD verification, predicates, deterministic sorting, contract stack/clobber checks, alignment normalization. Compare canonical event dumps/state hashes, not unstable wall-clock timestamps.

**Native x86-64 M0 integration:** a Sapphire-built freestanding ELF with named loop/call/store and deterministic exit; launch, stop, breakpoint twice, step original instruction, inspect GP/SIMD as supported, read RAM across a page boundary, verify source location, clear/detach, compare expected bytes/state/output. Test NX/read-only mappings, inaccessible pages, bad PID, attach denied, SIGTRAP vs application signals, code change at breakpoint, and cleanup. No privilege escalation. Do not attach to unrelated running processes.

**Protocol:** replay recorded RSP/KDP conversations using an assembly mock peer; split every frame at every boundary; unsupported-feature/error replies; malformed/recursive XML; duplicate/stale control requests; stop arriving during a large trace transfer; reconnect with new session generation; UART ring overrun. Optional real GDB/QEMU compatibility tests are external-tool integration, not required runtime dependencies.

**Bare-metal:** assembly boot fixtures under `qemu-system-x86_64` and `qemu-system-aarch64`, `-display none`, `-net none`, no passthrough/host device/GPU, bounded execution timeout, and unique project-build-directory Unix sockets/serial logs. x86 fixture includes explicit real→protected→long-mode transitions; AArch64 fixture selects documented EL and vector setup. Test breakpoint/step/context restore, watchpoint, safe memory fault, exception reentrancy, SMP partial stop, and UART backpressure. Use TCG unless a test explicitly declares another accelerator.

**Replay:** record/replay selected single-core QEMU virtual-machine fixtures twice, compare logical event/state hashes, then reverse to stores/faults/syscall-like boundaries; corrupt/drop an input and require a detected mismatch. Pin machine, CPU model, firmware, disk baseline, QEMU and plugin ABI versions. Disable auto-added devices/network; isolate all replay output. Single-CPU replay first; never assume arbitrary SMP replay support.

**GPU without GPU access:** golden PM4/Adreno/SPIR-V bytes assembled from existing constants, synthetic queue/fence/wave records, captured files supplied by their owner, code-version/provenance tests, malformed nested streams, generation-specific decoding, and differential synthetic dispatches. Physical capture/replay is a separate manual, exclusive-machine test target with an explicit safety checklist. It is not a dependency of `test-defogger`.

**Scale/performance:** synthetic generator in assembly; genuinely write/read 1e9 varied events only in opt-in benchmarks; small deterministic smoke counterpart in CI. Measure RSS/cache budgets, indexes, chunk loss/recovery, O(viewport) work counters, p95/p99 navigation, cancellation, and control-priority during trace floods.

**Determinism:** assemble twice and compare bytes; run parser/query/script tests with different worker counts and compare canonical output; fixed seeds for fuzz generators; packet/replay inputs content-addressed; explicit failure rather than a “pass” when a required backend is unavailable. Generic `test-defogger` may report optional integration skips, but milestone acceptance cannot count a skipped essential test as passed.

## 10. Phased roadmap and independent implementation lanes

**Sizing convention:** rough new/ported maintained Sapphire assembly KLOC, excluding fixture data/generated tables, plus elapsed time for one experienced full-time implementer including tests. These are planning ranges, not commitments. Shared schemas/tests and integration add overhead; full universal native OS/device replay remains a long-term program.

| Milestone | Usable increment / deliverables | Acceptance tests | Dependencies | Rough size |
|---|---|---|---|---|
| **M0 — native vertical slice** | Native x86-64 freestanding headless CLI; launch + single-thread attach; stop/continue; explicit SW/HW execution breakpoint; `si`; GP regs; bounded RAM reads; map/load-bias handling; listing-backed source provenance; baseline native x86 decode/verified listing display with safe unknown-byte fallback; effect ledger; `caps`. | Own Sapphire ELF loop/store/call fixture: break→regs→step→memory→source; breakpoint restoration/PC semantics; application SIGTRAP; page-boundary reads; attach denial; detach state/bytes; no interpreter/shared-library runtime; no GPU/display. | Usable assembler execution path and assembly ELF fixture; **no** trace DB or GUI prerequisite. | 5–9 KLOC; 4–7 weeks. |
| **M1 — reliable control + remote** | Task/exec/signal state machine; xstate/SIMD; data watchpoints; first TUI; RSP client + bounded target XML; QEMU x86/A64 and x86 16/32 modes as decoded targets; versioned `.defogger` export/import; register/ABI descriptors. | Multi-thread stop coherence, clone/exec/lifecycle, overlapping BP/watch limits, signals, RSP transcripts + real headless QEMU, source GC/relaxation/template cases, known xstate vectors. | M0 target/API contracts. `.defogger` exporter can start independently once schema agreed. | 8–14 KLOC; 6–10 weeks. |
| **M2 — scalable history** | KTR append/read/recovery; column batches + raw/RLE/delta codec; metadata/loss; rebuildable KIDX; PC/source/address postings; LOD timeline; offline `seek/find/lastwrite`; packet raw attachment; import/export minimal Perfetto. | Crash-tail recovery at every chunk boundary, malformed files, exact canonical round trip, missing evidence queries, long-interval LOD, worker-count determinism; opt-in 1e9-event warm navigation benchmark. | M0 API/state IDs; capture adapters can remain mocks. M1 helps real captures but is not a trace-format dependency. | 10–18 KLOC; 8–12 weeks. |
| **M3 — trustworthy reverse reference** | Fixed-private-RAM single-step audit recorder; register/page images/deltas; exact offline reverse for declared coverage; assembly QEMU observation plugin; controlled single-core QEMU record/replay controller and snapshot seeks. | Reverse to each known store and first fault; registers/pages agree with forward oracle; attempted≠retired; missing memory delta rejects exactness; QEMU replay hashes match and output is isolated. | M2 trace/snapshot core; M1 RSP; pinned external QEMU. Plugin and audit recorder can be independent lanes. | 7–12 KLOC; 6–10 weeks. |
| **M4 — freestanding remote targets** | Tiny KDP x64/A64 stubs, UART framing/credits, per-core context, fault-safe memory access, hardware breakpoint/watchpoint adapters; host KDP client; optional RSP gateway. | Headless bare QEMU tests on both ISAs; full context restoration; nested exception and partial SMP stop; duplicate requests; transport loss; stop control survives trace flood; byte/RAM footprint budgets. | Frozen target API/KDP definitions from M0/M1. Can run in parallel with M2/M3; no trace DB required for basic stub. | 8–14 KLOC; 7–11 weeks. |
| **M5 — contracts + automation + diff** | Runtime contract activation/preservation/net stack checks; exact/sampled stack-peak distinctions; predicate + host script VM; indexed assertions; cross-x86/A64 anchor alignment and output diff; no inferior JIT. | Deliberate GP/vector/flag clobber and stack violations; restored temporary values; recursion/unwind inconclusive cases; undefined input remains unknown without dataflow; budgeted script failure; ASLR-equal and transient-divergent cross-arch traces. | M1 provenance/contract metadata; M2 queries; M3 for exact dynamic histories. Basic entry/exit checks do not require M3. | 9–16 KLOC; 8–12 weeks. |
| **M6 — declarative devices + controlled native replay pilot** | KHD schema/validator/packer; RDNA2/3/a7xx packet/register tables; safe offline device/transaction views and CPU/GPU sync correlation; separately gated rr-style single-task Linux replay for a narrow syscall/CPU-feature whitelist. | Golden packet/field/variant tests, NOP-length exception, malformed indirect-buffer cases, unknown MMIO denied; synthetic CPU/GPU correlation; native replay repeatability, PMU validation or explicit refusal, rejected unsupported syscall/device/shared-memory workload. | KHD can start after M0 schema work; device browsing needs M2; native replay needs M3 foundations and a validated PMU environment. Neither lane blocks the other. | 12–22 KLOC plus 3–10 KLOC descriptions; 10–18 weeks. |
| **M7 — native GUI + provenance-rich GPU analysis** | Optional CPU-rendered Wayland UI; fast linked packet/memory/timeline/counter/contract views; RDNA2/3 semantic diff; shader IR/native provenance; pluggable **capability-gated** wave/register/perf imports; AMD host perf sampling when permitted. | Headless GUI tests only in isolated GUI test environment at implementation time; no live display requirement; identical command results across TUI/GUI; warm frame budgets; synthetic differing wave widths; available-vs-inferred wave labels; counter unit/precision tests. | M2/M5/M6 view APIs and descriptions. GUI shell can start much earlier with mock models; use the offscreen skill for future graphical tests. | 10–18 KLOC; 8–14 weeks. |
| **M8 — expanded coverage / hardening** | PT/ETM/ETE import/decoding from fixtures; AMD-supported branch/sample paths; improved native replay/task coverage where validated; optional LZ4; richer declarative ISA effects; new OS backends/probe adapters as separately scoped increments; optional authorized physical GPU trace ingestion. | Loss/resync/code-version hardware traces; golden branches; replay rejects unsupported topology; codec fuzz tests; capability matrix across real backends; independent resource/overhead benchmarks; exclusive hardware acceptance only on approved idle equipment. | Stable formats and M3/M6 correctness; individual backends can be parallel. | 15–35+ KLOC; 3–6+ months, with each new OS/device a separate estimate. |

The baseline through M5 is already a useful debugger, reverse-history tool, and contract-aware regression system. Summing these ranges mechanically is misleading because module work overlaps, tables grow independently, and replay/per-OS hardware work dominates uncertainty. A small experienced team is appropriate; “universal debugger in a few thousand lines” is not credible for this feature list.

### 10.1 Parallel work packages with low merge contention

Freeze small schema documents and `api/` records first. Assign ownership boundaries:

| Lane | Owned files / work | Inputs / integration boundary |
|---|---|---|
| A: native control | `target/linux/`, `platform/linux/`, native integration fixtures | Target API, register IDs, effect/stop semantics |
| B: trace database | `trace/`, `tests/defogger/*trace*`, navigation benchmarks | Event schema, address/entity IDs; mock captures sufficient |
| C: metadata + CPU decode | `src/debug_info.asm` and narrow emit hook; `provenance/`; separate decoder files per target ISA | `.defogger` schema, shared immutable ISA tables; one owner for any assembler hook |
| D: remote bare metal | `stub/x86_64/`, `stub/aarch64/`, `stub/common/`; host KDP framing owner agreed once | KDP target API; per-ISA stub implementers edit separate files |
| E: RSP and external interop | `target/rsp/`, `adapters/qemu/`, recorded protocol fixtures | Target API; plugin ABI version independent of KDP |
| F: hardware descriptions | `descriptions/`, `desc/`, `decode/` | KHD ABI and pure decode API; AMD/Adreno descriptions independent |
| G: analysis | `contract/`, `script/`, `diff/` with distinct sub-owners | Snapshot/query/provenance APIs; golden fixtures, not ptrace internals |
| H: front ends | `ui/tui*`, later `ui/wayland*` and widgets | View model + asynchronous query API; mock models from day one |

Avoid simultaneous edits to root `Makefile`, `src/sapphire.asm`, enum/ID registries, and common KDP/KTR schema files. Use `tools/defogger/build.mk`, separate composition regions, reserved versioned extension namespaces, and a single integration owner for shared hooks. Parallelism is not permission to evolve incompatible trace/provenance schemas independently.

### 10.2 Milestone exit rules

Each milestone ships an executable scenario, a script reproducing it, deterministic golden/negative fixtures, updated capability matrix, measured binary/RAM/trace overhead, and documented unsupported paths. A backend is not “supported” because its register names exist. A replay implementation is not “exact” because one test printed the same result.

## 11. Capture feasibility matrix and residual risks

| Requested observation | Native ptrace | Bare stub | QEMU/model | Hardware trace/analyzer / privileged driver |
|---|---|---|---|---|
| CPU instruction stepping/registers | User context; strong but intrusive | Available privilege/core context | Model-supported state | Probe-specific |
| All CPU loads/stores | No; decode/step/instrument with major limits | No automatic complete history | TCG callbacks + completion/coverage limits | Platform-specific data trace, often unavailable |
| Syscall/signal boundaries | Yes with correct ptrace event handling | OS absent or OS-specific hook | Guest kernel/context aware | Kernel trace integration |
| Interrupt chronology | Only observed process effects | Handler-entry subset, missing external assertions | Modeled device/CPU events | Controller/bus trace |
| MMIO | Not universal; unsafe reads prohibited | Selected safe reads, not automatic transaction taps | Modeled MMIO | Driver/probe/analyzer-specific |
| DMA / PCIe transactions | Not inferred from RAM changes | Needs engine hooks or hardware support | Modeled device traffic | IOMMU/driver traces are partial; wire TLPs need suitable analyzer |
| Submitted PM4/Adreno buffers | Only captured/authorized mappings | Known owned buffers | Modeled/synthetic devices | Driver/capture support; submit≠execute |
| GPU waves/registers | Not a ptrace facility | Vendor debug hardware/firmware needed | Only with suitable GPU model | Vendor/driver/debug support, often restricted |
| GPU occupancy/stalls/cache counters | Not from CPU perf automatically | Device-specific registers, effects/privilege | Functional models rarely predict real performance | Vendor counter/trace support; statistical vs exact |
| Complete native reverse replay | Restricted engineered envelope only | No generic external-world rewind | Strongest controlled reference route | Branch traces alone insufficient |

Major risks:

1. **Provenance completeness:** current text listings are useful but need a stable post-layout machine format; shader and dynamic command-buffer provenance needs additional generation/version links.
2. **Implementation-host mismatch:** the existing toolchain internals are AArch64; native x64 decoder/host work must be budgeted, not “reused” by filename.
3. **Replay scope explosion:** concurrency, shared devices, GPU execution, timing races, nondeterministic instructions, and kernel-visible state each expand the envelope. Favor explicit refusal over plausibly wrong replay.
4. **Observer overhead:** rate math, loss markers, control responsiveness, per-source rings, and explicit policy are necessary. Never stall an uncontrolled real-time target to preserve a trace without authorization.
5. **ISA semantics complexity:** decoding bytes is easier than modeling faults, partial writes, undefined flags, memory ordering, or portable execution. Keep decoder, effect model, and emulator capability separate.
6. **Bare-metal state ownership:** debug registers, exception vectors, SIMD state, higher privilege, watchdogs, and DMA are platform resources. Stubs require an integration contract; they are not magically safe drop-in interrupt handlers.
7. **Massive-history UX:** LOD/index construction consumes time and disk; precomputed visualization is fast only after the relevant summaries exist. Never hide an O(N) ingestion behind a “16 ms seek” claim.
8. **Operational safety:** debugger ports and traces expose arbitrary program memory, secrets, and source. Keep trace data local by default, restrictive file modes, bounded parsers, and authenticated external tunnels. Research fetched public documentation only; no project code or credentials were uploaded.

## 12. Sources and what was actually borrowed

Public sources consulted on 2026-11-30. These references support the architectural comparisons, not unmeasured Defogger performance claims. Live `master/main` source links are moving targets; implementation work should pin tested revisions.

* **[S1] GDB Remote Serial Protocol:** <https://sourceware.org/gdb/download/onlinedocs/gdb.html/Remote-Protocol.html>; vendor packet naming/queries: <https://sourceware.org/gdb/current/onlinedocs/gdb.html/General-Query-Packets.html>. Interoperability and negotiation.
* **[S2] GDB target descriptions:** <https://sourceware.org/gdb/current/onlinedocs/gdb.html/Target-Descriptions.html>. XML register/feature descriptions; GDB itself uses Expat, but a bounded independent consumer does not need to.
* **[S3] LLDB remote extensions:** <https://lldb.llvm.org/resources/lldbgdbremote.html>. Dynamic target/register discovery and protocol-performance motivation.
* **[S4] QEMU record/replay:** <https://www.qemu.org/docs/master/system/replay.html>; gdbstub: <https://www.qemu.org/docs/master/system/gdb.html>. icount, nondeterministic inputs, snapshots, reverse commands, and accelerator-specific break/watch support.
* **[S5] QEMU TCG plugins:** <https://www.qemu.org/docs/master/devel/tcg-plugins.html>. API versioning, pre-execution instruction callbacks, successful memory callbacks, and instrumentation lifecycle.
* **[S6] rr project:** <https://rr-project.org/>; architecture/usage links on that page. Record once/replay/reverse, stable replay state, restricted execution assumptions.
* **[S6b] rr current x86 counter support source:** <https://raw.githubusercontent.com/rr-debugger/rr/master/src/PerfCounters_x86.h>. Explicit AMD Zen4 microarchitecture recognition, not proof of local PMU availability.
* **[S7] Pernosco overview:** <https://pernos.co/about/overview/>; on-prem workflow: <https://github.com/Pernosco/on-prem/blob/main/README.md>. Omniscient database/query workflow, precomputed state, dataflow and source navigation.
* **[S8] Microsoft TTD concepts:** <https://github.com/microsoft/WinDbg-Samples/blob/master/TTD/docs/Concepts.md>; overview: <https://learn.microsoft.com/en-us/windows-hardware/drivers/debuggercmds/time-travel-debugging-overview>. Trace/index split, logical positions/fragments/gaps, queryable process history. No private binary-format internals inferred.
* **[S9] Perfetto buffer/dataflow design:** <https://perfetto.dev/docs/concepts/buffers>. Shared staging buffers, loss, asynchronous capture, write-throughput emphasis.
* **[S10] Perfetto clock synchronization:** <https://perfetto.dev/docs/concepts/clock-sync>. Clock IDs and snapshot graph, including GPU clocks.
* **[S11] Perfetto trace processor architecture:** <https://perfetto.dev/docs/design-docs/trace-processor-architecture>. Incremental import/tokenize/sort/columnar query architecture.
* **[S12] Perfetto wire schema:** <https://github.com/google/perfetto/blob/main/protos/perfetto/trace/trace.proto>; <https://github.com/google/perfetto/blob/main/protos/perfetto/trace/trace_packet.proto>. Streamable repeated packets, rather than a mandatory whole-file in-memory object.
* **[S13] Tracy:** <https://github.com/wolfpld/tracy>; technical manual linked from its README. Remote CPU/GPU telemetry, allocations, locks, context switches, interactive profiling views.
* **[S14] Undo comparison:** <https://undo.io/resources/undo-vs-rr>. Vendor explanation of DBT versus PMU/ptrace-based replay and snapshot/re-execution. Performance figures are product/workload-specific claims, not used as Defogger estimates.
* **[S15] magic-trace:** <https://github.com/janestreet/magic-trace>. Intel PT ring-triggered control-flow visualization, documented platform limits and 2–10% overhead range.
* **[S16] Ghidra SLEIGH:** <https://ghidra.re/ghidra_docs/languages/html/sleigh.html>. Declarative decode/display/context and p-code semantics separation.
* **[S17] Mesa rules-ng documentation:** <https://cgit.freedesktop.org/mesa/mesa/plain/src/freedreno/registers/rules-fd.txt>; directory: <https://cgit.freedesktop.org/mesa/mesa/tree/src/freedreno/registers>; example upstream rnndb: <https://github.com/envytools/envytools/blob/master/rnndb/fifo/nv_object.xml>. Domains, fields, enums, arrays, variants, symbolic translation. Hardware context: <https://docs.mesa3d.org/drivers/freedreno.html>.
* **[S18] SystemRDL 2.0:** <https://accellera.org/downloads/standards/systemrdl>. Single-source register description and generated views.
* **[S19] IP-XACT:** <https://accellera.org/downloads/standards/ip-xact>. Standard XML metadata, memory maps, interfaces, variants, exchange scope.
* **[S20] CMSIS-SVD:** <https://arm-software.github.io/CMSIS_5/SVD/html/svd_Format_pg.html>. Device/peripheral/register/field/enumeration model, addressable units, permissions and access side effects.
* **[S21] Kaitai Struct:** <https://kaitai.io/>. Declarative binary layouts, dependent structured parsing and generated-parser approach; used as design inspiration, not a runtime dependency.
* **[S22] Gforth introduction to stacks/postfix:** <https://www.complang.tuwien.ac.at/forth/gforth/Docs-html/Stacks-and-Postfix-notation.html>. Stack-language implementation model; not a proposal to embed Gforth.
* **[S23] RAD Debugger:** <https://github.com/EpicGames/raddebugger>; project technical README: <https://raw.githubusercontent.com/EpicGames/raddebugger/master/README.md>. Native debugger UX and conversion to a query-friendly dedicated debug-info representation. Defogger borrows the fast native-view/materialized-metadata direction, not RAD's implementation language or platform assumptions.

## Final recommendation

Approve M0 with a narrow, measurable contract: **a native x86-64, no-libc debugger that correctly controls one owned Sapphire-built Linux ELF and explains its instructions with trustworthy source provenance**. Freeze event/position/address/capability semantics before parallel implementation. Develop trace indexing, remote stubs, descriptions, and front ends as independent consumers of those semantics. Make exactness, uncertainty, observer effects, and backend limits visible from the first command; that is the foundation that makes later “universal” debugging credible.
