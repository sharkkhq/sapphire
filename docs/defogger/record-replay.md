# Defogger Record / Replay & Reverse Debugging (M3)

Status: **Implemented (Wave 3–4 — `defogger-rec`)**.
Design reference: `docs/defogger/architecture.md` §2.5, §3, §11; `docs/defogger/ktr-format.md`.

All shipped components are written in pure freestanding Kyogre x86-64 assembly with zero libc/GLib dependencies, verified with `kyogre advise --contracts` (0 violations, 0 UNPROVEN in lane B).

---

## 1. Architecture & Module Layout

| Module | Role |
|---|---|
| `tools/defogger/replay/schema.asm` | Layer 0 binary schemas: `KdbrDeltaChunkHdr` (`"KDRD"`), `KdbrStepHdrV2` (16B compact v2/v3) + `KdbrStepHdrV1` (32B legacy v1), typed delta sub-records (`DELTA_REG_GP`, `DELTA_MEM`, `DELTA_XSTATE`, `DELTA_MEM_UNKNOWN`, `DELTA_STOP_EVENT`, plus v3 `DELTA_A64_FP_CTRL`, `DELTA_A64_VREG`, `DELTA_A64_ZREG`, `DELTA_A64_PREG`, `DELTA_A64_FFR`), `QemuTcgEvent` (`"QTCG"`), and `REV_ERR_*` status codes |
| `tools/defogger/replay/delta_codec.asm` | Layer 1 single-source-of-truth KDRD delta encoder (v2 + v3 A64 SIMD/FP/SVE) and version-tagged decoder (v3 + v2 + legacy v1 on-disk readability), shared by `audit.asm`, `reverse.asm`, `diff/tracer_x64.asm`, `diff/tracer_a64.asm`, `diff/slice.asm`, and `contract/offline.asm` |
| `tools/defogger/capture/audit.asm` | Tier A Linux native single-step audit recorder → KTR v1 |
| `tools/defogger/replay/reverse.asm` | Zero-OS reverse state reconstruction engine over KTR v1 (`rev_open`, `rev_goto`, `rev_step_forward`, `rev_step_backward`, `rev_continue_backward`, `rev_read_mem`, `rev_last_write`) |
| `tools/defogger/replay/verify.asm` | Forward-oracle vs backward-reconstruction round-trip verifier (`rev_verify_roundtrip`) |
| `tools/defogger/replay/controller.asm` | Session controller binding `RevCtx` + in-memory KIDX sidecar (`ctrl_open`, `ctrl_close`) |
| `tools/defogger/replay/commands.asm` | Command registration table (`kdbr_cmd_table`, `kdbr_lookup_cmd`) for Lane A (`tools/defogger/main.asm`) |
| `tools/defogger/replay/rec_driver.asm` | Standalone CLI driver `defogger-rec` (`record`, `replay`, `qemu-ingest`, `qemu-ctl`) |
| `tools/defogger/adapters/qemu/plugin.asm` | Pure-Kyogre-asm QEMU TCG plugin (`--format elf64-obj` + `ld -shared`, zero libc) |
| `tools/defogger/adapters/qemu/ingest.asm` | QEMU TCG binary event stream → KTR v1 + deterministic CRC32C hash |
| `tools/defogger/replay/qemu.asm` | QEMU `rr=replay` RSP reverse helpers (`bs`, `bc`) over `tools/defogger/target/rsp` |
| `tools/defogger/replay/qemu_ctl.asm` | QEMU RSP reverse controller module (`defogger-rec qemu-ctl`: `si`, `cont`, `bs`, `bc`, `hbp`, `rmhbp`, `reg`, `mem`) |

---

## 2. KTR v1 Schema Mapping (Zero Changes to `api/event.asm`)

No new `EVT_*` kinds were added to `tools/defogger/api/event.asm`. All events use the finalized KTR v1 envelope and chunk kinds:

1. **Canonical `KTR_CHUNK_EVENT_COLUMNS` stream** (enables native KIDX `kidx_seek_time`, `kidx_last_write`, and LOD queries):
   - `EVT_CPU_INSN`: `EVID_OBSERVED | EVID_RETIRED | EVID_COMPLETED` on normal step retirement; `EVID_OBSERVED | EVID_ATTEMPTED` (without `EVID_RETIRED`) on faulting instructions. `aux = step_idx`.
   - `EVT_MEM_ACCESS`: `EVID_OBSERVED | EVID_COMPLETED | EVID_MEM_WRITE`, `addr = ea`, `value = new_val_u64`, `aux = (step_idx << 32) | (len & 0xffffffff)`. Indexed directly by `kidx_last_write`.
   - `EVT_SYSCALL`: entry (`EVID_OBSERVED | EVID_ATTEMPTED`, `value = syscall_nr`) and exit (`EVID_OBSERVED | EVID_COMPLETED`, plus `EVID_PARTIAL` if unknown kernel memory effect).
   - `EVT_SIGNAL`: `pc = rip`, `addr = si_addr`, `value = signum`, `aux = (si_code << 32) | step_idx`.
   - `EVT_SNAPSHOT`: keyframe marker (`value = snapshot_epoch`, `aux = step_idx`).

2. **Keyframe Chunks** (emitted at step 0 and every `--keyframe N` steps):
   - `KTR_CHUNK_REG_IMAGE` (kind 10): `KtrSnapshotRegHdr` (40B) + `KdbrRegSnapExt` (16B: `known_mask`, `xstate_bytes`) + `UserRegsX64` (216B) + `xstate[xstate_bytes]`.
   - `KTR_CHUNK_PAGE_IMAGE` (kind 9): `KtrSnapshotPageHdr` (32B) + 4096B page image (`SNAP_PAGE_FULL`), or 0 data bytes when all zeros (`SNAP_PAGE_ZERO`).

3. **Exact Delta Chunks** (`KTR_CHUNK_BLOB`, kind 8):
   - Payload begins with `KdbrDeltaChunkHdr` (`magic = 0x4452444B` `"KDRD"`, `version = 2`, `flags` with optional `KDBR_DELTA_FL_LZ4 = 1`, `step_count`, `reserved = uncompressed_body_bytes`, `first_step`, `last_step`).
   - All x86-64 writers (`audit.asm`, `diff/tracer_x64.asm`) emit compact v2 (`KdbrStepHdrV2`, 16B; GP reg deltas as 1B `reg_idx < 27` + ULEB128(`old ^ new`); extended deltas as `0x80 | kind` + `u32 payload_bytes` + payload), and `diff/tracer_a64.asm` emits additive v3 (`version = 3`, identical framing with AArch64 SIMD/FP/SVE delta kinds) via the shared `tools/defogger/replay/delta_codec.asm`.
   - **Version-tagged v1/v2/v3 readability**: `delta_codec.asm` (`kdbr_dec_step_hdr` / `kdbr_dec_delta`) dispatches on `KdbrDeltaChunkHdr.version`, so v1, v2, and v3 KTR traces remain readable across `reverse.asm`, `diff/slice.asm`, and `contract/offline.asm`.
   - Typed delta sub-records:
     - `DELTA_REG_GP (1)`: v2/v3 compact `reg_idx (0..26)` + ULEB128(`old_val ^ new_val`); v1 `KdbrDeltaRegGp` (`old_val`, `new_val`)
     - `DELTA_MEM (2)`: `addr`, `len`, `mem_flags` (`DMEM_ZERO_PAGE` omits byte arrays), `old_bytes[len]`, `new_bytes[len]`
     - `DELTA_XSTATE (3)`: `offset`, `len`, `old_bytes[len]`, `new_bytes[len]` (8-byte slices; covers XMM/YMM/ZMM and Linux post-execve PKRU materialization at step 0)
     - `DELTA_MEM_UNKNOWN (4)`: `addr`, `len`, `reason`, `syscall_nr`
     - `DELTA_STOP_EVENT (5)`: `stop_kind`, `code`, `val0`, `val1`
     - `DELTA_A64_FP_CTRL (6)` *(v3)*: `fpcr`, `fpsr`, `sve_vl` (bytes, 0 if no SVE), `evid_flags` (`A64_FP_EVID_*`)
     - `DELTA_A64_VREG (7)` *(v3)*: `reg_idx (0..31)`, `xor_lo`, `xor_hi` (128-bit `V0..V31` XOR delta)
     - `DELTA_A64_ZREG (8)` *(v3)*: `reg_idx (0..31)`, `vl_bytes (16..256)`, `offset`, `len`, `xor_bytes[len]` (variable-VL SVE `Z0..Z31` slice XOR delta)
     - `DELTA_A64_PREG (9)` *(v3)*: `reg_idx (0..15)`, `pl_bytes (2..32)`, `xor_bytes[pl_bytes]` (SVE `P0..P15` XOR delta)
     - `DELTA_A64_FFR (10)` *(v3)*: `pl_bytes (2..32)`, `xor_bytes[pl_bytes]` (SVE `FFR` XOR delta)

---

## 3. Honest Provenance & Exactness Refusal

- **Attempted ≠ retired**: On any non-step stop (`SIGSEGV`, `SIGBUS`, `SIGFPE`, `SIGILL`, `SIGABRT`), the recorder emits `EVT_CPU_INSN` with `EVID_OBSERVED | EVID_ATTEMPTED` (never `EVID_RETIRED`) and marks the step with `STEP_FL_FAULT`.
- **Unknown stays unknown**:
  - Known syscalls (`read`, `write`, `pipe`, `pipe2`, `mmap`, `munmap`, `brk`, `clock_gettime`, `close`, `lseek`, `mprotect`, `getpid`, `gettid`, `exit`, `exit_group`) have their output buffers or mapped pages explicitly captured.
  - Any unknown syscall emits `DELTA_MEM_UNKNOWN` (`UNK_SYSCALL`) and marks `EVID_PARTIAL`; subsequent `rev_read_mem` calls overlapping an unknown region return `REV_ERR_UNKNOWN_MEM`.
  - Uncaptured pages return `REV_ERR_UNKNOWN_MEM` instead of fabricated zeros.
- **Exactness refusal**: `rev_open` validates the entire KTR file without truncating (`ktr_reader_validate_and_recover(..., 0)`), rejects any `KTR_CHUNK_LOSS`, verifies strict contiguous step numbering `0..total_steps-1`, and checks `delta_steps == insn_ev_count`. Corrupting a single byte or dropping a single delta chunk causes `defogger-rec replay` to refuse with `EXACTNESS_REFUSED` (exit code 2).

---

## 4. QEMU Tier (Pure-Assembly TCG Plugin & icount Replay)

### 4.1 Pure-Kyogre-Asm TCG Plugin (`libkdb_tcg.so`)
Built without libc or GLib:
```sh
./kyogre as --arch x86 --abi sysv_x64 --format elf64-obj -I . \
    tools/defogger/adapters/qemu/plugin.asm -o libkdb_tcg.o
ld -shared libkdb_tcg.o -o libkdb_tcg.so
```
- Exports `qemu_plugin_version` (`7`, pinned to QEMU 11.1.2 Plugin API v7) and `qemu_plugin_install`.
- Calls QEMU's exported C ABI functions via `extern` symbols; performs file/FIFO output via raw Linux `SYS_OPENAT`/`SYS_WRITE`/`SYS_CLOSE` syscalls.
- Note on SysV AMD64 ABI: `qemu_plugin_mem_value` is 24 bytes (> 16 bytes), so `qemu_plugin_mem_get_value(info)` uses the hidden-pointer return convention (`rdi = &ret_buf`, `esi = info`), with 16-byte stack alignment preserved across all C ABI calls.
- Because TCG instruction callbacks fire *before* execution, `ingest.asm` marks TCG `EVT_CPU_INSN` events as `EVID_OBSERVED | EVID_ATTEMPTED` and captures exceptions/interrupts via `qemu_plugin_register_vcpu_discon_cb`.

### 4.2 QEMU icount Record/Replay + RSP Reverse (`bs`/`bc`)
Tested headless on `qemu-system-aarch64` (`-accel tcg,thread=single -smp 1 -display none -net none -nodefaults -icount shift=auto,rr=record|replay,rrfile=...,rrsnapshot=init` with a qcow2 overlay):
- Two independent `rr=replay` runs with `libkdb_tcg.so` produce bit-identical `QemuIngestStats.event_crc32c` hashes (`0x96654dff` on `a64_bare.bin`).
- `tools/defogger/replay/qemu.asm` drives QEMU's gdbstub in `rr=replay` mode with `bs` (`reverse-stepi`) and `bc` (`reverse-continue`), verified to restore register values and stop at prior breakpoints.

---

## 5. Core CLI Integration (`tools/defogger/replay/commands.asm`)

`tools/defogger/main.asm` registers the reverse-debugging commands by importing `tools/defogger/replay/commands.asm`:
```asm
import "replay/commands.asm" as rcmd
```
- `rcmd.kdbr_cmd_table` contains `rcmd.KDBR_CMD_COUNT` (8) `KdbrCmdEntry` descriptors (`record`/`rec`, `reverse-stepi`/`rsi`, `reverse-continue`/`rc`, `last-write`/`lw`, `goto`/`g`, `when`/`w`, `verify`/`v`, `stepi`/`si`).
- `rcmd.kdbr_lookup_cmd(name_ptr, name_len) -> KDBR_CMD_*` (0 if not matched) dispatches into `audit.asm`, `controller.asm`, `reverse.asm`, and `verify.asm`.
- Compression and checksumming use the shared `tools/defogger/trace/lz4.asm` (8-byte qword copy + `xor`/`bsf` match extension) and `tools/defogger/trace/crc.asm` (cached SSE4.2 hardware CRC32C detection via `crc.bss`).
- Test suite: `bash tests/defogger/test_record.sh`.

---

## 6. Measured Overhead & Limitations (Wave 3 Before vs Wave 4 After)

Wave 4 upgrades Tier A (`audit.asm` + `reverse.asm`):
- **Streaming KTR deltas**: removed the 65,536-step / 8 MiB arena cap by replacing the flat per-step RAM table in `reverse.asm` with a chunk-level `RevBlobLoc[16384]` index (>50M steps in a 4 MiB arena) and unlimited default `max_steps`.
- **v2 compact deltas + LZ4 + dirty-page keyframes**: GP register deltas use 1-byte `reg_idx` + ULEB128(`old ^ new`) XOR encoding; anonymous `mmap` uses zero-byte `DMEM_ZERO_PAGE`; delta blobs are LZ4-compressed (`KDBR_DELTA_FL_LZ4`); periodic keyframes after epoch 0 snapshot only dirty pages; 4 KiB code-page cache eliminates per-step `process_vm_readv` and `PTRACE_GETSIGINFO` on normal `SIGTRAP`.
- **Multi-thread per-thread streams**: `PTRACE_O_TRACECLONE` tracks up to 16 threads with round-robin 32-step quanta, independent per-thread `source_id` streams, and per-thread dirty-page masks.

Measured on host (AMD Zen 4, Linux x86-64, `nice -n 10`):

| Workload | Steps | Keyframes | Before (Wave 3) | After (Wave 4) |
|---|---:|---:|---|---|
| `stores_loop` (`kf=16`) | 74 | 5 | 5,569 steps/s, 1,859 B/insn (137.6 KiB) | 5,732 steps/s, **810 B/insn** (60.0 KiB) |
| `pipe_mmap` (`kf=8`) | 37 | 5 | 14,718 steps/s, 3,947 B/insn (146.0 KiB) | 17,931 steps/s, **1,482 B/insn** (54.8 KiB) |
| `fault_demo` (`kf=4`) | 7 | 2 | 2,793 steps/s, 7,128 B/insn (49.9 KiB) | 4,025 steps/s, **4,369 B/insn** (30.6 KiB) |
| `stream_loop` (`kf=8192`) | 100,006 | 13 | *(refused >65,536 cap)* | **165,262 steps/s, 13 B/insn** (1.25 MiB) |
| `loop10m` (`kf=65536`) | 10,000,006 | 153 | *(refused >65,536 cap)* | **166,949 steps/s, 12 B/insn** (118.3 MiB) |
| `mt_audit` (2 threads, `kf=64`) | 197 | 4 | *(single-thread only)* | 54,641 steps/s, 353 B/insn (`threads=2`) |

### Limitations
- Only the explicit syscall whitelist has modeled memory output buffers; unknown syscalls are honestly marked `DELTA_MEM_UNKNOWN`.
- Up to 16 concurrent threads and 256 tracked 4 KiB writable pages per session in the default arena.
- QEMU `rr=record|replay` requires single-vCPU TCG (`-accel tcg,thread=single -smp 1`) and a writable qcow2 snapshot overlay for `rrsnapshot=init`.
