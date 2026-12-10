# Defogger Performance Capture, Attribution & Export (`defogger-perf`)

Status: **Implemented (Wave 3, Lane D)**
Pure Sapphire x86-64 assembly — zero libc, zero external runtime dependencies, 100% contract-verified (`sapphire check --target sysv_x64 --contracts` reports 0 findings and 0 UNPROVEN).

---

## 1. Architecture & Module Layout

| File | Layer | Purpose |
|---|---|---|
| `tools/defogger/capture/perf/abi.asm` | Layer 0 | Linux `perf_event_open` UAPI structs (`PerfEventAttr` 128B), AMD Family 19h raw PMC codes, IBS Op/Fetch raw payload offsets, proposed KTR perf event kinds (`20..23`) |
| `tools/defogger/capture/perf/sys.asm` | Layer 1 | Direct x86-64 Linux syscalls (`perf_event_open`, `ioctl`, `mmap`, `poll`, `ptrace`, `clock_gettime`), sysfs PMU type discovery, `CLOCK_MONOTONIC` ↔ `RDTSC` bracketed calibration, `perf_spawn_stopped` |
| `tools/defogger/capture/perf/ring.asm` | Layer 1 | Counting-mode PMC group manager (group read format + multiplexing detection/scaling) and sampling-mode mmap ring reader with `lfence` acquire / `mfence` release ordering on `data_head`/`data_tail` |
| `tools/defogger/capture/perf/ktr_emit.asm` | Layer 2 | Converts PMC counters, PMC+LBR samples, IBS Op/Fetch samples, `PERF_RECORD_LOST`, and clock calibration pairs into KTR v1 events via `tools/defogger/trace/writer.asm` |
| `tools/defogger/capture/perf/report.asm` | Layer 2 | Reads KTR v1 traces, maps sample IPs to `.defogger` source lines (`tools/defogger/provenance/sidecar.asm`) and annotated x86-64 disassembly (`tools/defogger/arch/x86/`), computes IBS miss/latency attribution, LBR mispredict rates, and hottest basic blocks reconstructed from LBR stacks |
| `tools/defogger/capture/perf/commands.asm` | Layer 0/1 | `perf_cmd_table` wired into `tools/defogger/main.asm` CLI integration (`perf stat/record/report/export`) |
| `tools/defogger/capture/perf/out.asm` | Layer 1 | Freestanding stdout formatting & file-read helpers |
| `tools/defogger/capture/perf_driver.asm` | Driver | Standalone `defogger-perf` ELF64 executable (`stat`, `record`, `report`, `export`, `--help`) with 64 KiB EINTR/short-write-safe buffered export I/O (`drv_export_write`, `drv_export_flush`, `drv_write_all`) and cached SSE4.2 CRC32C (`crc.bss`) |
| `tools/defogger/export/perfetto.asm` | Layer 1 | Freestanding, deterministic hand-written Protobuf encoder for Perfetto `Trace` (`.pftrace`) and Chrome Trace Event JSON fallback |

---

## 2. Evidence Classes, Skid, and Multiplexing Invariants

Defogger never conflates sampled statistical observations with exact instruction counts or exact retirement ledgers:

| Facility | Evidence Class | Skid / Precision | Caveats |
|---|---|---|---|
| Counting PMCs (`stat`, `running == enabled`) | `EVID_OBSERVED` (`[EXACT: 100% running]`) | Aggregate over child lifetime; no IP attribution | `instructions` counter on Zen 4 matched ptrace single-step within ±1 instruction on `tiny_exact` (606 vs 605) |
| Counting PMCs (`stat`, `running < enabled`) | `EVID_OBSERVED \| EVID_PARTIAL` (`[MULTIPLEXED/SCALED]`) | Statistical scaling `raw * enabled / running` | Both raw count and `enabled_ns`/`running_ns` are always stored and printed; scaled numbers are never presented as exact |
| Core PMC overflow samples (`EVT_PERF_SAMPLE`) | `EVID_SAMPLED` | **Arbitrary skid** (typically 1+ instructions past the triggering instruction, e.g. `dec ecx` after a DRAM load) | Useful for coarse hotspot density; use IBS Op for precise load/store attribution |
| AMD IBS Op (`EVT_PERF_IBS_OP`) | `EVID_SAMPLED` | **Tagged-op RIP** (0-skid attribution to the sampled micro-op's instruction) | Statistical sampling of ops; DC miss latency is cycles from miss to fill, not exclusive pipeline stall time |
| AMD IBS Fetch (`EVT_PERF_IBS_FETCH`) | `EVID_SAMPLED` | Tagged fetch linear address | Statistical fetch-path latency/IC-miss sampling |
| AMD LbrExtV2 (`EVT_PERF_LBR`) | `EVID_SAMPLED` | 16 most recent taken branches at each PMC overflow sample | Not a continuous execution trace; basic blocks `[older.to_ip .. newer.from_ip]` are reconstructed per sample stack |

---

## 3. AMD Family 19h (Zen 4) PMC Event Codes

Core raw PMC config encoding (`PERF_TYPE_RAW = 4`): `event[7:0]` in `config[7:0]`, `umask[7:0]` in `config[15:8]`, `event[11:8]` in `config[35:32]`.

References: AMD PPR Family 19h (pub 55901), `/sys/bus/event_source/devices/cpu/events/*`, and `docs/defogger/research/cpu-debug.md §7.1`.

| Slot | Name | Raw Config | AMD Event / Umask | Group | Notes |
|---:|---|---:|---|---:|---|
| 0 | `cycles` | `0x0076` | `LsNotHaltedCyc` (sysfs `cpu-cycles`) | 0 | Non-halted core cycles |
| 1 | `instructions` | `0x00C0` | `ExRetInstr` (sysfs `instructions`) | 0 | Retired instructions |
| 2 | `branches` | `0x00C2` | `ExRetBrn` (sysfs `branch-instructions`) | 0 | Retired branches |
| 3 | `branch-misses` | `0x00C3` | `ExRetBrnMisp` (sysfs `branch-misses`) | 0 | Retired mispredicted branches |
| 4 | `l1d-miss` | `0xFF60` | `L2CacheReqStat` umask `0xFF` (sysfs `cache-references`) | 1 | L2 cache requests from L1 misses |
| 5 | `l2-miss` | `0x0964` | `CoreToL2CacheableRequestAccessStatus` umask `0x09` (sysfs `cache-misses`) | 1 | L2 cache misses from DC/IC fills |
| 6 | `l3-dram` | `0x0844` | `LsAnyFillsFromSys` umask `0x08` | 1 | DRAM/IO fills (L3 misses) |
| 7 | `stall-fe` | `0x00A9` | `DeNoDispatchPerSlot.NoOpsFromFrontend` (sysfs `stalled-cycles-frontend`) | 1 | Frontend stall proxy |
| 8 | `stall-be` | `0xF7AE` | `DeNoDispatchPerSlot.BackendStalls` umask `0xF7` | 1 | Backend dispatch stall proxy |

**Why Group 0 has 4 counters and Group 1 has 5:** Zen 4 provides 6 core PMCs, and Linux's NMI watchdog (`kernel.nmi_watchdog=1`) reserves 1 core PMC, leaving **5** schedulable core PMCs per logical CPU. Putting 6 counters in one atomic group causes `running_ns == 0` (unschedulable). Splitting into Group 0 (4 core counters) and Group 1 (5 cache/stall counters) guarantees both groups schedule cleanly (~50% each in full `stat`, and 100% non-multiplexed in `--core-only` or alongside a 5th sampling PMC in `record`).

---

## 4. AMD IBS Op/Fetch & LbrExtV2 at `perf_event_paranoid=2`

All capture operates strictly on a spawned child process (never system-wide, never touching `perf_event_paranoid`):

1. **Spawn handshake (`perf_spawn_stopped`)**: child calls `PTRACE_TRACEME` then `execve`; parent waits for initial `SIGTRAP` before the child executes its first user instruction, opens and enables all perf fds on the child PID with `exclude_kernel=1`, then calls `PTRACE_DETACH` so the child runs at native speed with zero ptrace stops.
2. **IBS PMU discovery**: dynamically reads `/sys/bus/event_source/devices/ibs_op/type` and `/sys/bus/event_source/devices/ibs_fetch/type` (never hardcodes boot-specific PMU type IDs).
3. **IBS `swfilt` at `paranoid=2`**: sets `exclude_kernel=1` and `config2 = 1` (`swfilt=1`), does **not** set `exclude_hv` (rejected with `EINVAL` by Linux's AMD IBS driver), and rounds `sample_period` to a multiple of 16.
4. **Verified Zen 4 IBS Op raw payload (`PERF_SAMPLE_RAW`, 68 bytes)**:
   - `+0`: `u32 caps` (`0xBFF` on Zen 4)
   - `+4`: `IBS_OP_CTL`, `+12`: `IBS_OP_RIP`, `+20`: `IBS_OP_DATA` (`comp_to_ret[15:0]`, `tag_to_ret[31:16]`, branch flags `[39:32]`), `+28`: `IBS_OP_DATA2` (data source `[4:0]`), `+36`: `IBS_OP_DATA3` (`LdOp[0]`, `StOp[1]`, `DcMiss[7]`, `DcLinAddrValid[17]`, `L2Miss[20]`, `DcMissLat[47:32]`), `+44`: `IBS_DC_LINAD`, `+52`: `IBS_DC_PHYSAD`, `+60`: `IBS_BR_TARGET`.
5. **LbrExtV2**: `PERF_SAMPLE_BRANCH_STACK` with `branch_sample_type = PERF_SAMPLE_BRANCH_USER | PERF_SAMPLE_BRANCH_ANY` captures 16-entry branch stacks on Zen 4.
6. **Ring buffer memory ordering (`perf_ring_drain`)**: loads `data_head`, executes `lfence` (acquire) before reading ring payload (handling wraparound cleanly), executes `mfence` (release) before writing updated `data_tail`.

---

## 5. KTR v1 Event Mapping & Clock Calibration

All perf timestamps use `CLOCK_MONOTONIC` (`use_clockid=1`, `clockid=1`). `defogger-perf record` records bracketed `CLOCK_MONOTONIC` ↔ `RDTSC` calibration pairs (`KTR_CHUNK_CLOCK_CAL` + `EVT_CLOCK_CAL`) at capture start and end.

Proposed reserved perf event kinds (range `20..27`, fitting in `KidxChunkEntry.kind_mask` bits `0..31` without modifying `tools/defogger/api/event.asm`):

| Kind | Name | `pc` | `addr` | `value` | `aux` |
|---:|---|---|---|---|---|
| 13 | `EVT_PERF_SAMPLE` | Sample IP | Sample ADDR | Event config (`0x76`) | Record `misc` |
| 15 | `EVT_CLOCK_CAL` | `tsc_mid` | `mono_before_ns` | `mono_after_ns` | Method (`1`) |
| 16 | `EVT_LOSS` | `0` | `0` | `lost_count` | `LOSS_REASON_RING_FULL` |
| 20 | `EVT_PERF_COUNTER` | `counter_id` (0..8) | `raw_count` | `time_enabled_ns` | `time_running_ns` |
| 21 | `EVT_PERF_IBS_OP` | `IBS_OP_RIP` | `IBS_DC_LINAD` (or 0) | `IBS_OP_DATA3` | `comp_to_ret:16 \| tag_to_ret:16 \| br_flags:8 \| data_src:8` |
| 22 | `EVT_PERF_IBS_FETCH` | `IBS_FETCH_LINAD` | `IBS_FETCH_PHYSAD` | `IBS_FETCH_CTL` | `IBS_FETCH_CTL_EXT` |
| 23 | `EVT_PERF_LBR` | `from_ip` | `to_ip` | `branch_flags` | `(sample_seq << 32) \| (idx << 16) \| stack_len` |

---

## 6. Perfetto Protobuf & Chrome JSON Export

`tools/defogger/export/perfetto.asm` streams any KTR v1 file deterministically (identical KTR ⇒ byte-identical output) through `perf_driver.asm`'s **64 KiB EINTR/short-write-safe output buffer** (`g_exp_buf`, `drv_export_write`/`drv_export_flush`/`drv_write_all`), with KTR chunk validation accelerated by cached SSE4.2 CRC32C detection (`crc32c_has_hw` in `tools/defogger/trace/crc.asm` `crc.bss`):
- **Perfetto `.pftrace`** (`--format perfetto`, default): hand-encoded Protobuf wire format emitting `Trace.packet` (field 1) containing:
  - `TrackDescriptor` (field 60) for `kdb.perf.samples`, `kdb.perf.ibs_op`, `kdb.perf.ibs_fetch`, `kdb.perf.lbr` (wire track names retained for format stability), `ibs.load_miss_lat_cyc`, and counter tracks `pmc.*` (slots 0..8)
  - `ClockSnapshot` (field 6) mapping `CLOCK_MONOTONIC` (builtin ID 6) ↔ `TSC` (custom ID 64)
  - `TrackEvent` (field 11) with `TYPE_INSTANT` (3) + `DebugAnnotation` (`pc`) and `TYPE_COUNTER` (4) for PMC counters and IBS DC miss latencies
- **Chrome Trace JSON** (`--format json`): deterministic `{"traceEvents":[...]}` with `ph:"i"` and `ph:"C"` events in microseconds.

Run the perf test suite with `bash tests/defogger/test_perf.sh`.

---

## 7. Measured Results & Overhead (Ryzen 9 7950X, Linux 7.2.15, `paranoid=2`)

- **`compute_ipc`**: `IPC = 3.33`, branch mispredict `0.00%`, `l3-dram = 0`.
- **`branch_misp`**: `IPC = 0.94`, branch mispredict `20.00%`; `report` attributes `52%–54%` LBR mispredict rate to the exact `je` line (`branch_misp.asm:30`, top mispredict line).
- **`ptr_chase`** (64 MiB LCG ring): `IPC = 0.01`, `l2-miss ≈ 4.0M`, `l3-dram ≈ 2.8M`; `report` attributes >3,000 IBS DC/L3 misses with `avg_lat ≈ 343–350` cycles to the exact `mov rax, qword [rbx + rax]` line (`ptr_chase.asm:49`, 0-skid), while PMC overflow samples land 1 instruction later on `dec ecx` (`ptr_chase.asm:50`), clearly demonstrating PMC skid vs IBS precision.
- **`tiny_exact` exactness**: ptrace single-step = `605` instructions; `defogger-perf stat --core-only` = `606` instructions (`[EXACT: 100% running]`, delta = `1` instruction).
- **Sampling overhead**: on `compute_ipc` (33.65 ms baseline), `defogger-perf record --period 500000` (PMC+LBR+IBS Op+IBS Fetch + KTR compression) ran in 38.60 ms (`+14.7%` end-to-end including process spawn, perf fd setup, and KTR disk flush).

---

## 8. Wave 4 Additions & Limitations

- **Multi-thread capture**: counting mode (`stat` and `record`'s stat group) enables `PERF_ATTR_INHERIT` to aggregate across all child threads (`mt_compute`: ~200M instructions across 2 threads). Sampling mode (`record`) uses `PTRACE_O_TRACECLONE` with per-thread PMC+LBR and IBS rings (up to 16 threads) and ring fan-out polling, attributing samples from every thread by `actor_id = tid`.
- **PIE/ASLR load bias**: `record` reads `/proc/<pid>/maps` at the initial post-exec stop, skips non-file mappings (`[vdso]`), computes `load_base = start - offset`, and writes a `PerfLoadBiasRec` (`"PLDB"`) into `KTR_CHUNK_PROVENANCE`. `report` computes `load_bias = load_base - image_org` and subtracts it for `.defogger` source-line lookup and `--bin` disassembly (`pie_compute` verified under live ASLR).
- **Uncore PMU detection**: probes `/sys/bus/event_source/devices/{amd_l3,amd_df,amd_uncore}/type` via `perf_probe_uncore`, reports presence/absence cleanly, and never fails when uncore PMUs are absent (`amd_uncore` not loaded) or blocked by `perf_event_paranoid=2`.
- **No kernel/system-wide profiling**: restricted to user-space (`exclude_kernel=1`) on own child by `perf_event_paranoid=2`.
- **No `trace_processor` installed on host**: protobuf validation uses a strict wire-format decoder in `tests/defogger/test_perf.sh`.
