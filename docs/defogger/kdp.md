# KDP v1 — Defogger Debug Protocol Specification

**Status:** Frozen v1 wire specification (derived from `docs/defogger/architecture.md` §1.4).  
**Byte order:** Little-endian for all multi-byte header and payload fields.  
**Scope:** Native binary protocol between Defogger host clients and bare-metal or remote debug stubs.

## 1. Frame Format

Every KDP v1 frame consists of a fixed **40-byte header** followed by `payload_bytes` of payload data:

| Offset | Size | Field | Type | Description |
|---:|---:|---|---|---|
| 0 | 4 | `magic` | `u8[4]` | ASCII `"KDP1"` (`0x3150444B` little-endian) |
| 4 | 2 | `header_bytes` | `u16` | Must be `40` in v1 |
| 6 | 1 | `major` | `u8` | Protocol major version (`1`) |
| 7 | 1 | `minor` | `u8` | Protocol minor version (`0`) |
| 8 | 2 | `type` | `u16` | Message type ID (`KDP_MSG_*`) |
| 10 | 2 | `flags` | `u16` | Bitmask (`KDP_FLAG_*`) |
| 12 | 4 | `stream_id` | `u32` | Logical stream (`KDP_STREAM_*`) |
| 16 | 8 | `request_id` | `u64` | Client-assigned request correlation & idempotency token |
| 24 | 8 | `sequence` | `u64` | Per-stream monotonic sequence number |
| 32 | 4 | `payload_bytes` | `u32` | Byte length of following payload |
| 36 | 4 | `crc32c` | `u32` | CRC32C over 40-byte header (with `crc32c=0`) + payload |

### 1.1 Checksum (CRC32C)

CRC32C uses the Castagnoli reflected polynomial `0x82F63B78`, initial state `0xFFFFFFFF`, and final XOR `0xFFFFFFFF`. The checksum is computed over the 40-byte header with bytes `[36..39]` set to zero, immediately followed by `payload_bytes` of payload. Software and hardware (`crc32` instruction) implementations MUST produce identical results.

### 1.2 Transport Framing

- **UART / byte-stream serial (COBS):** The raw frame (`40 + payload_bytes` bytes) is encoded with Consistent Overhead Byte Stuffing (COBS) so no `0x00` bytes appear inside the encoded frame, followed by a single `0x00` delimiter byte. Receivers ignore empty zero-length frames (consecutive `0x00` bytes) for clean resynchronization. QEMU `-chardev socket` attached to a guest UART carries the guest's COBS-framed UART stream directly.
- **Reliable local/TCP stream (raw):** Direct `[header(40) || payload(payload_bytes)]` framing without COBS overhead (negotiated or transport-configured).

### 1.3 Size Limits and Bounds Checking

- Default control frame maximum payload: `4096` bytes (small bare-metal stubs advertise a smaller `max_frame`, e.g. `512` or `1024` bytes, in `HELLO`).
- Negotiated bulk frame maximum: up to `1 MiB`.
- Receivers MUST validate `header_bytes == 40`, `major == 1`, `payload_bytes <= max_payload`, and `40 + payload_bytes == frame_len` before dereferencing payload data.

## 2. Streams, Flags, and Credits

### 2.1 Stream IDs

| ID | Name | Purpose |
|---:|---|---|
| 0 | `KDP_STREAM_CONTROL` | Synchronous control requests and replies |
| 1 | `KDP_STREAM_STOP` | Asynchronous `STOP_NOTIFY` events (highest TX priority) |
| 2 | `KDP_STREAM_META` | Target/register/memory-map descriptions |
| 3 | `KDP_STREAM_BULK` | Large memory transfers |
| 4 | `KDP_STREAM_TRACE` | Reserved for trace streaming |

### 2.2 Header Flags

| Bit | Mask | Name | Meaning |
|---:|---:|---|---|
| 0 | `0x0001` | `KDP_FLAG_REPLY` | Frame is a reply to a request with matching `request_id` |
| 1 | `0x0002` | `KDP_FLAG_ERROR` | Reply payload is a `KdpError` record (`err_code:u32, detail:u32`) |
| 2 | `0x0004` | `KDP_FLAG_IDEMPOTENT_HIT` | Reply was served from the stub's `request_id` cache without re-execution |
| 3 | `0x0008` | `KDP_FLAG_CREDIT_UPDATE` | Advisory credit replenishment |

### 2.3 Credits and Ordering

Each peer advertises initial per-stream receive credits in `HELLO` (and may replenish via `KDP_MSG_CREDITS`). Stop notifications (`KDP_STREAM_STOP`) always have reserved transmit budget and MUST NOT be blocked behind bulk or trace streams.

## 3. Stop-Generation Tokens and Idempotency

### 3.1 Stop-Generation Tokens (`stop_gen: u64`)

- The stub maintains a monotonically increasing `stop_gen` counter (starting at `1` on the initial stop, incremented by `1` on every subsequent stop).
- Control requests that inspect or mutate stopped state include `stop_gen` in their payload.
- If `req.stop_gen != 0` and `req.stop_gen != current_stop_gen`, the stub MUST reject the request with `KDP_ERR_STALE_STOP_GEN` so stale requests cannot corrupt or misread a newer stop. (`req.stop_gen == 0` acts as a wildcard for simple stateless probes.)

### 3.2 Idempotent `request_id` Cache

UART retries or duplicate deliveries MUST NOT execute non-idempotent control operations (`STEP`, `CONTINUE`, `BP_SET`, `WP_SET`, `WRITE_MEM`, `WRITE_REGS`) twice.

- The stub maintains a bounded ring cache (minimum 4 entries; baseline 8 entries) keyed by non-zero `request_id`.
- On receiving a valid request with `request_id != 0` matching a cached entry, the stub immediately returns the cached reply header/payload with `KDP_FLAG_IDEMPOTENT_HIT` set, without re-executing the operation.
- Requests with `request_id == 0` bypass the cache.

## 4. Capability TLVs

Capabilities are exchanged as packed Type-Length-Value records:

```text
tag: u16, len: u16, value: u8[len]
```

- Bit 15 (`0x8000`) of `tag` is the **mandatory** flag.
- Unknown optional TLVs (`(tag & 0x8000) == 0`) MUST be skipped cleanly.
- Unknown mandatory TLVs (`(tag & 0x8000) != 0`) MUST fail with `KDP_ERR_UNSUP_CAP`.

| Tag | Name | Value Encoding |
|---:|---|---|
| `0x0001` | `KDP_TLV_ARCH` | `u32` (`1` = x86-64, `2` = AArch64) |
| `0x0002` | `KDP_TLV_MAX_FRAME` | `u32` maximum frame payload bytes |
| `0x0003` | `KDP_TLV_HW_BP_SLOTS` | `u32` available hardware execute breakpoint slots |
| `0x0004` | `KDP_TLV_HW_WP_SLOTS` | `u32` available hardware watchpoint slots |
| `0x0005` | `KDP_TLV_SW_BP` | `u32` (`1` = supported) |
| `0x0006` | `KDP_TLV_FAULT_SAFE_MEM` | `u32` (`1` = fault-safe read/write recovery installed) |
| `0x0007` | `KDP_TLV_FP_SIMD` | `u32` (`0` = none, `1` = FXSAVE/FP, `2` = XSAVE/SIMD) |
| `0x0008` | `KDP_TLV_REENTRANCY_GUARD` | `u32` (`1` = active) |
| `0x0009` | `KDP_TLV_IDEMPOTENT_CACHE` | `u32` cache slot depth |
| `0x000A` | `KDP_TLV_CREDITS` | `u32` initial per-stream credits |
| `0x000B` | `KDP_TLV_SMP_CORES` | `u32` online core count (`>= 1`) |
| `0x000C` | `KDP_TLV_KSP1_COND` | `u32` (`1` = in-stub KSP1 conditional breakpoints supported) |
| `0x000D` | `KDP_TLV_IRQ_HALT` | `u32` (`1` = interrupt-driven UART RX break-in enabled) |
| `0x000E` | `KDP_TLV_X86_MODES` | `u32` supported x86 mode bitmask (bit 0 = 64, bit 1 = 32, bit 2 = 16) |
| `0x000F` | `KDP_TLV_BULK_XFER` | `u32` (`1` = chunked `KDP_MSG_BULK_READ` / `KDP_MSG_BULK_WRITE` supported) |

## 5. Message Set v1

### 5.1 Message Type IDs

| Type | Name | Direction | Summary |
|---:|---|---|---|
| `0x0001` | `KDP_MSG_HELLO` | Req / Reply | Session handshake, versions, session_gen, stop_gen, max_frame, credits, TLVs |
| `0x0002` | `KDP_MSG_CAPS` | Req / Reply | Capability TLV query/negotiation |
| `0x0003` | `KDP_MSG_TARGET_DESC` | Req / Reply | Architecture, privilege level, HW counts, register schema |
| `0x0004` | `KDP_MSG_STOP_NOTIFY` | Target → Host | Async stop notification on `KDP_STREAM_STOP` |
| `0x0010` | `KDP_MSG_READ_REGS` | Req / Reply | Read register bank (`0` = GP/core, `1` = FP/SIMD/xstate) |
| `0x0011` | `KDP_MSG_WRITE_REGS` | Req / Reply | Write one or more registers by ID |
| `0x0012` | `KDP_MSG_READ_MEM` | Req / Reply | Fault-safe memory read (returns partial bytes + fault reason) |
| `0x0013` | `KDP_MSG_WRITE_MEM` | Req / Reply | Fault-safe memory write (returns bytes written + fault reason) |
| `0x0014` | `KDP_MSG_CORE_INFO` | Req / Reply | SMP core count, selected core, rendezvous ack/timeout masks, mode bits, KSP1 round-trips saved |
| `0x0015` | `KDP_MSG_SELECT_CORE` | Req / Reply | Select active core for per-core `READ_REGS`/`WRITE_REGS`/`STEP` |
| `0x0016` | `KDP_MSG_BULK_READ` | Req / Reply | Chunked, resumable multi-frame read of register banks or memory (`KDP_STREAM_BULK`) |
| `0x0017` | `KDP_MSG_BULK_WRITE` | Req / Reply | Chunked, resumable multi-frame write of register banks or memory (`KDP_STREAM_BULK`) |
| `0x0020` | `KDP_MSG_BP_SET` | Req / Reply | Set software (`kind=1`) or hardware execute (`kind=2`) breakpoint |
| `0x0021` | `KDP_MSG_BP_CLEAR` | Req / Reply | Clear breakpoint by `bp_id` |
| `0x0022` | `KDP_MSG_WP_SET` | Req / Reply | Set hardware watchpoint (`access`: `1`=write, `2`=read, `3`=rw) |
| `0x0023` | `KDP_MSG_WP_CLEAR` | Req / Reply | Clear watchpoint by `wp_id` |
| `0x0024` | `KDP_MSG_BP_SET_COND` | Req / Reply | Attach/clear verified `KSP1` predicate bytecode on an existing breakpoint |
| `0x0030` | `KDP_MSG_STEP` | Req / Reply | Single-step instruction(s) |
| `0x0031` | `KDP_MSG_CONTINUE` | Req / Reply | Resume target execution |
| `0x0032` | `KDP_MSG_HALT` | Req / Reply | Asynchronous break-in (UART RX interrupt or poll) |
| `0x0033` | `KDP_MSG_DETACH` | Req / Reply | Remove stub breakpoints/watchpoints and release target |
| `0x0040` | `KDP_MSG_CREDITS` | Bidirectional | Replenish stream credits |
| `0x0100..0x01FF` | `KDP_MSG_TRACE_*` | Reserved | Trace streaming (`START`, `STOP`, `BATCH`, `LOSS`, `FLUSH`) |
| `0x0200..0x02FF` | Reserved | Reserved | Future protocol extensions |

### 5.2 Payload Layouts

#### `KDP_MSG_HELLO` (`0x0001`)
- **Request:** `client_major:u8, client_minor:u8, pad:u16, client_max_frame:u32, tlvs...`
- **Reply:** `server_major:u8, server_minor:u8, pad:u16, max_frame:u32, session_gen:u64, stop_gen:u64, credits:u32, state:u32, tlvs...`

#### `KDP_MSG_TARGET_DESC` (`0x0003`)
- **Request:** empty
- **Reply:** `arch_id:u32, endian:u8 (0=LE), ptr_bytes:u8, priv_level:u8, pad:u8, hw_bp_count:u32, hw_wp_count:u32, core_reg_count:u32, core_reg_bytes:u32, fp_reg_bytes:u32, flags:u32`
  - `arch_id`: `1` = x86-64, `2` = AArch64, `3` = x86-16 (real mode), `4` = x86-32 (protected mode).
  - `ptr_bytes`: `8` (64-bit), `4` (x86-32), or `2` (x86-16).
  - `priv_level`: CPL on x86 (`0`), EL on AArch64 (`1` or `2`).

#### `KDP_MSG_STOP_NOTIFY` (`0x0004`, stream 1)
- **Payload (32 bytes):** `stop_gen:u64, stop_reason:u32, core_id:u32, pc:u64, detail:u64`
  - `stop_reason`: `1` = LAUNCH/INIT, `2` = HALT, `3` = SW_BP, `4` = HW_BP, `5` = STEP, `6` = WATCHPOINT, `7` = APP_TRAP, `8` = FAULT, `9` = REENTRANT.
  - `detail`: BP/WP ID, fault address, or syndrome/DR6.

#### `KDP_MSG_READ_REGS` (`0x0010`)
- **Request (16 bytes):** `stop_gen:u64, bank:u32, pad:u32`
- **Reply:** `stop_gen:u64, bank:u32, avail_bytes:u32, data[avail_bytes]`
  - Bank `0` (`KDP_BANK_CORE`):
    - x86 (192 bytes = 24 × u64): `RAX, RBX, RCX, RDX, RSI, RDI, RBP, RSP, R8..R15, RIP, RFLAGS, CS, SS, DR6, DR7, DS, ES`. In 16-bit real mode, `RIP` holds 16-bit `IP`, `CS`/`DS`/`ES`/`SS` hold real-mode selectors, and `STOP_NOTIFY.pc` reports the linear address `(CS << 4) + IP`.
    - AArch64 (272 bytes = 34 × u64): `X0..X30, SP, PC (ELR_EL1), PSTATE (SPSR_EL1)`.
  - Bank `1` (`KDP_BANK_FP` / `KDP_BANK_XSTATE`):
    - x86-64: full XSAVE area (up to 2688 bytes with AVX-512, per CPUID `0xD` layout) when XSAVE is enabled, else 512-byte FXSAVE area. Note: QEMU TCG does not emulate `avx512f`; live AVX-512 stub verification requires real AVX-512 hardware or KVM, while the XSAVE layout path is verified offline against native host CPUID `0xD` values.
    - AArch64: `Q0..Q31` (512 bytes) + `FPCR` (8 bytes) + `FPSR` (8 bytes) = 528 bytes.
  - Bank `2` (`KDP_BANK_SVE`): AArch64 SVE state at any active vector length `VL` (16..256 bytes, 128..2048 bits): `vl_bytes:u32, flags:u32, Z0..Z31 (32*VL), P0..P15 (16*(VL/8)), FFR (VL/8)` — total `8 + 32*VL + 17*(VL/8)` bytes (554 B at 128b up to 8744 B at 2048b). `flags` bit 0 = SVE valid, bit 1 = streaming mode active (`SVCR.SM`), bit 2 = FFR valid (`!SM || FA64`). Use `KDP_MSG_BULK_READ`/`KDP_MSG_BULK_WRITE` when total size exceeds `max_frame - 16`.
  - Bank `3` (`KDP_BANK_XSTATE_LAYOUT`): x86-64 CPUID `0xD` layout descriptor (`xcr0:u64, xsave_bytes:u32, flags:u32, comp_off[10]:u32, comp_sz[10]:u32`).
  - Bank `4` (`KDP_BANK_SME`): AArch64 SME control & metadata (16 bytes): `svcr:u64` (bit 0 = `SM`, bit 1 = `ZA`), `svl_bytes:u32` (streaming VL from `RDSVL`), `flags:u32` (bit 0 = SME present, bit 1 = SME2/`ZT0` present, bit 2 = `FA64` present, bit 3 = `ZA` active, bit 4 = `ZT0` active). Writing bytes `0..7` updates `SVCR` on resume.
  - Bank `5` (`KDP_BANK_ZA`): AArch64 SME `ZA` matrix (`SVL * SVL` bytes, up to 65536 bytes at 2048-bit SVL) when `SVCR.ZA == 1` (else `KDP_ERR_UNSUP_CAP`). Transferred via `KDP_MSG_BULK_READ` / `KDP_MSG_BULK_WRITE`.
  - Bank `6` (`KDP_BANK_ZT0`): AArch64 SME2 `ZT0` lookup table register (64 bytes) when SME2 is present and `SVCR.ZA == 1` (else `KDP_ERR_UNSUP_CAP`).

#### `KDP_MSG_WRITE_REGS` (`0x0011`)
- **Request:** `stop_gen:u64, bank:u32, count:u32, [reg_idx:u32, pad:u32, value:u64] * count`
  - For `bank == 0` (`KDP_BANK_CORE`): `reg_idx` is the 64-bit register index.
  - For `bank == 1` (`KDP_BANK_FP` / `KDP_BANK_XSTATE`): `reg_idx` is an 8-byte-aligned byte offset into the FP/XSAVE save area (`value` writes 8 bytes at that offset, enabling writes to `Q0..Q31`, `FPCR`, `FPSR`, `XMM`, `YMM`, `ZMM`, and `K0..K7`).
- **Reply (8 bytes):** `status:u32, written:u32`

#### `KDP_MSG_CORE_INFO` (`0x0014`) / `KDP_MSG_SELECT_CORE` (`0x0015`)
- **CORE_INFO Request:** empty
- **CORE_INFO Reply (32 bytes):** `online_cores:u32, active_core:u32, ack_mask:u32, timeout_mask:u32, non_atomic:u32, mode_bits:u32, cond_saved_rt:u64`
- **SELECT_CORE Request (16 bytes):** `stop_gen:u64, core_id:u32, pad:u32` → **Reply (8 bytes):** `core_id:u32, status:u32`

#### `KDP_MSG_BULK_READ` (`0x0016`) / `KDP_MSG_BULK_WRITE` (`0x0017`) — Chunked Resumable Bulk Transfer
Used for register banks (e.g. AArch64 SVE at VL > 512b, SME `ZA` up to 64 KiB) and memory regions exceeding the 3072-byte single-frame stub limit. Each chunk travels in its own KDP v1 frame on `KDP_STREAM_BULK` (`3`) with an independent header `sequence` and per-frame `crc32c`. Because every request carries an explicit byte `offset` and `chunk_seq`, any corrupted or lost chunk can be retried/resumed directly from its byte offset without restarting from offset 0.

- **BULK_READ Request (40 bytes):** `stop_gen:u64, target_kind:u32 (0=regs, 1=mem), bank_or_space:u32, base_addr:u64, offset:u32, max_len:u32, chunk_seq:u32, flags:u32`
- **BULK_READ Reply (32 + `chunk_len` bytes, on `KDP_STREAM_BULK`):** `stop_gen:u64, total_bytes:u32, offset:u32, chunk_len:u32, chunk_seq:u32, flags:u32, status:u32, data[chunk_len]`
  - `chunk_len` is clamped to `min(max_len, max_frame - 32, remaining)`.
  - `flags`: bit 0 (`KDP_BULK_FLAG_MORE`) = more bytes remain (`offset + chunk_len < total_bytes`); bit 1 (`KDP_BULK_FLAG_LAST`) = final chunk; bit 2 (`KDP_BULK_FLAG_FAULT`) = memory fault encountered (with `status = KDP_ERR_FAULT`).
  - For `target_kind == 0` (regs), `total_bytes` reports the full byte size of `bank_or_space` (allowing size discovery with `offset=0`).
  - For `target_kind == 1` (mem), the stub reads from `base_addr + offset` via its fault-safe memory reader.
- **BULK_WRITE Request (40 + `chunk_len` bytes):** `stop_gen:u64, target_kind:u32 (0=regs, 1=mem), bank_or_space:u32, base_addr:u64, offset:u32, chunk_len:u32, chunk_seq:u32, flags:u32, data[chunk_len]`
- **BULK_WRITE Reply (24 bytes, on `KDP_STREAM_BULK`):** `stop_gen:u64, offset:u32, written:u32, chunk_seq:u32, status:u32`
  - For `target_kind == 0` (regs), bytes are written at `offset` within the register bank (read-only metadata headers such as `KDP_BANK_SVE.vl_bytes` are preserved).
  - For `target_kind == 1` (mem), bytes are written to `base_addr + offset` via the fault-safe memory writer.

#### `KDP_MSG_BP_SET_COND` (`0x0024`)
- **Request:** `stop_gen:u64, bp_id:u32, ksp_len:u32, ksp_bytes[ksp_len]` (`ksp_len <= 256`; `0` clears the condition)
- **Reply (8 bytes):** `bp_id:u32, status:u32`
- Bytecode is verified on receipt via in-stub `KSP1` verifier; invalid bytecode returns `KDP_ERR_BAD_ARGS`. When the breakpoint triggers, the stub evaluates the predicate in-stub under hard instruction and memory budgets: `KSP_RES_FALSE` increments `cond_saved_rt` and transparently resumes without a host round-trip.

#### `KDP_MSG_READ_MEM` (`0x0012`)
- **Request (24 bytes):** `stop_gen:u64, space:u32, flags:u32, addr:u64, len:u32` (padded to 32 bytes: `+ pad:u32`)
- **Reply:** `addr:u64, requested:u32, read_len:u32, fault_reason:u32, pad:u32, data[read_len]`
  - On fault at offset `k < len`, stub returns `read_len = k` and `fault_reason = KDP_ERR_FAULT` (with `KDP_FLAG_ERROR` clear if partial or set if `read_len == 0`; in both cases `fault_reason != 0` reports the fault cleanly without hanging).

#### `KDP_MSG_WRITE_MEM` (`0x0013`)
- **Request:** `stop_gen:u64, space:u32, flags:u32, addr:u64, len:u32, pad:u32, data[len]`
- **Reply (16 bytes):** `addr:u64, written:u32, fault_reason:u32`

#### `KDP_MSG_BP_SET` (`0x0020`) / `KDP_MSG_BP_CLEAR` (`0x0021`)
- **BP_SET Request (24 bytes):** `stop_gen:u64, kind:u32 (1=SW, 2=HW_EXEC), size:u32, addr:u64`
- **BP_SET Reply (8 bytes):** `bp_id:u32, status:u32`
- **BP_CLEAR Request (16 bytes):** `stop_gen:u64, bp_id:u32, pad:u32`
- **BP_CLEAR Reply (8 bytes):** `bp_id:u32, status:u32`

#### `KDP_MSG_WP_SET` (`0x0022`) / `KDP_MSG_WP_CLEAR` (`0x0023`)
- **WP_SET Request (24 bytes):** `stop_gen:u64, access:u32 (1=W, 2=R, 3=RW), size:u32, addr:u64`
- **WP_SET Reply (8 bytes):** `wp_id:u32, status:u32`
- **WP_CLEAR Request (16 bytes):** `stop_gen:u64, wp_id:u32, pad:u32`
- **WP_CLEAR Reply (8 bytes):** `wp_id:u32, status:u32`

#### `KDP_MSG_STEP` (`0x0030`) / `KDP_MSG_CONTINUE` (`0x0031`) / `KDP_MSG_HALT` (`0x0032`) / `KDP_MSG_DETACH` (`0x0033`)
- **STEP Request (16 bytes):** `stop_gen:u64, count:u32, flags:u32` (`flags & 1` = `KDP_STEP_FLAG_ONE_CORE`: step only the selected core while keeping other SMP cores parked) → **Reply (8 bytes):** `status:u32, pad:u32` (followed asynchronously by `STOP_NOTIFY` when step completes).
- **CONTINUE Request (16 bytes):** `stop_gen:u64, flags:u32, pad:u32` → **Reply (8 bytes):** `status:u32, pad:u32` (followed asynchronously by `STOP_NOTIFY` on next stop).
- **HALT Request (8 bytes):** `flags:u32, pad:u32` → **Reply (16 bytes):** `status:u32, pad:u32, stop_gen:u64`.
- **DETACH Request (8 bytes):** `flags:u32, pad:u32` → **Reply (8 bytes):** `status:u32, pad:u32`.

## 6. Error Codes

| Code | Name | Meaning |
|---:|---|---|
| 0 | `KDP_OK` | Success |
| 1 | `KDP_ERR_BAD_MAGIC` | Invalid magic or header version/size |
| 2 | `KDP_ERR_BAD_CRC` | CRC32C mismatch |
| 3 | `KDP_ERR_BAD_LEN` | Truncated or oversized frame/payload |
| 4 | `KDP_ERR_UNSUP_TYPE` | Unknown or unsupported message type |
| 5 | `KDP_ERR_UNSUP_CAP` | Unknown mandatory capability TLV |
| 6 | `KDP_ERR_STALE_STOP_GEN` | Request `stop_gen` does not match current stop |
| 7 | `KDP_ERR_FAULT` | Memory access caused hardware fault |
| 8 | `KDP_ERR_NO_SLOTS` | Breakpoint/watchpoint slots exhausted |
| 9 | `KDP_ERR_NOT_FOUND` | Unknown breakpoint/watchpoint ID |
| 10 | `KDP_ERR_BAD_ARGS` | Invalid size, alignment, bank, or access mode |
| 11 | `KDP_ERR_NOT_STOPPED` | Target is not in stopped state |
| 12 | `KDP_ERR_REENTRANT` | Nested exception / reentrancy guard triggered |
