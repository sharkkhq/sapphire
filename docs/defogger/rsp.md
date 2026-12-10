# Defogger RSP Client (`tools/defogger/target/rsp/`)

Pure Sapphire x86-64 assembly GDB Remote Serial Protocol (RSP) client, bounded `target.xml` parser, Linux TCP/Unix-domain socket transport, standalone `rspcli` driver, and mock-peer replay test suite.

## Module Layout

| File | Role | OS Calls |
|---|---|---|
| `tools/defogger/target/rsp/types.asm` | Layer 0 records, error codes, feature flags, stop replies, register descriptors, `RspTransport`, `RspCtx` | None |
| `tools/defogger/target/rsp/proto.asm` | Framing (`$...#xx`), 8-bit checksum, binary escaping (`}`), RLE decode (`*`), ack/no-ack state machine, buffered byte reader for arbitrary split reads, Ctrl-C (`0x03`), hex codecs with `'x'` unavailability tracking | None (vtable) |
| `tools/defogger/target/rsp/xml.asm` | `qXfer:features:read` pagination + iterative bounded `target.xml` parser (`<architecture>`, `<feature>`, `<reg>`, `<xi:include>`) and `qXfer:memory-map:read` memory-map parser (`fetch_memory_map`, `memmap_find_region`) | None (vtable) |
| `tools/defogger/target/rsp/client.asm` | High-level RSP operations: `qSupported`, `QStartNoAckMode`, `QNonStop`/`vStopped`, `vCont?`, `?`, `g`/`G`, `p`/`P`, `rsp_read_regs_bulk`, `m`/`M`/`X`, `c`/`s`/`vCont`, `bs`/`bc` (`rsp_reverse_step`/`rsp_reverse_continue`), `Z0`–`Z4`/`z`, `H`, `qfThreadInfo`/`qsThreadInfo`, `T`/`S`/`W`/`X` stop replies, `O` console packets, `qRcmd`, `D`/`D;pid`, `k`, Ctrl-C | None (vtable) |
| `tools/defogger/target/rsp/transport_linux.asm` | Linux TCP loopback (`127.0.0.1:port`, `TCP_NODELAY`) and Unix-domain socket (`AF_UNIX`) implementation of `RspTransport`, with optional hex transcript logging | Linux sockets |
| `tools/defogger/target/rsp/rspcli.asm` | Standalone native x86-64 CLI driver (`--tcp`, `--unix`, `--transcript`, `-e`/`--command`) | Linux I/O |
| `tools/defogger/target/rsp/mock_test.asm` | Pure-assembly mock-peer replay & protocol stress tests | Linux file/stdout |

## Conceptual Mapping to `tools/defogger/core` & `tools/defogger/target/linux`

The RSP client exposes the same conceptual target model as `tools/defogger/target/linux/ptrace.asm` (`TargetCtx`) without modifying `core/` or `target/linux/`:

| Conceptual Operation | `target/linux` (`ptrace.asm` / `memory.asm` / `breakpoints.asm`) | `target/rsp` (`client.asm` / `xml.asm`) |
|---|---|---|
| Session state | `TargetCtx.state` (`TARGET_NONE/STOPPED/RUNNING/EXITED`) | `RspCtx.state` (`RSP_STATE_NONE/STOPPED/RUNNING/EXITED`) |
| Connect / attach | `launch` / `attach` | `connect_unix` / `connect_tcp_loopback` + `rsp_handshake` + `fetch_target_xml` |
| Detach / kill | `detach` / `kill_target` | `rsp_detach` (`D` or `D;pid` in `multiprocess+`) / `rsp_kill` (`k`) |
| Stop classification | `wait_and_decode` -> `STOP_*` | `rsp_recv_stop` / `rsp_parse_stop` -> `RSP_STOP_*` (signal, swbreak, hwbreak, watch/rwatch/awatch + `watch_addr`, exited, terminated) |
| Run control | `step_one` / `cont` | `rsp_step` (`vCont;s` or `s`) / `rsp_continue` (`vCont;c` or `c`) / `rsp_vcont` / `rsp_interrupt` (`0x03`) / `rsp_reverse_step` (`bs`) / `rsp_reverse_continue` (`bc`) / `rsp_set_nonstop` (`QNonStop`) |
| Registers | `get_regs` / `set_regs` | `rsp_read_all_regs` (`g`, with per-byte `avail_bits` bitmap) / `rsp_write_all_regs` (`G`) / `rsp_read_reg` (`p`) / `rsp_write_reg` (`P`) / `rsp_read_regs_bulk` |
| Memory | `read_mem` / `write_mem` | `rsp_read_mem` (`m`, chunked) / `rsp_write_mem` (`M`, chunked) / `rsp_write_mem_bin` (`X`, binary escaped) / `fetch_memory_map` (`qXfer:memory-map:read`) |
| Breakpoints / watchpoints | `sw_bp_*`, `hw_bp_*` | `rsp_insert_bp` (`Z0`–`Z4`) / `rsp_remove_bp` (`z0`–`z4`) |
| Threads | TID tracking | `rsp_list_threads` (`qfThreadInfo`/`qsThreadInfo`), `rsp_set_thread` (`H`) |

## Invariants & Protocol Rules

- **Unknown stays unknown:** Unavailable register bytes (`xx`/`XX`) in `g`, `p`, and `T` inline registers are never silently converted to zero. `rsp_read_reg` returns `RSP_ERR_UNAVAIL`, `rsp_read_all_regs` clears the corresponding bits in `avail_bits` and returns the unavailable byte count in `rdx`, and `RspInlineReg.avail` is set to `0`. `rspcli` prints `<unavailable>`.
- **Bounded `target.xml` parser:** Iterative (no call-stack recursion) with `RSP_MAX_XML_DEPTH = 4` for `<xi:include>` and `RSP_MAX_XML_TOTAL = 262144` bytes total. Standard external `<!DOCTYPE target SYSTEM "gdb-target.dtd">` boilerplate is skipped without fetching; any `<!ENTITY` or internal DTD subset (`[...]`) is rejected with `RSP_ERR_XML_ENTITY`. Unknown `<feature>` blocks remain parsed and inspectable as raw registers.
- **No-ack & checksum recovery:** Negotiates `QStartNoAckMode` when advertised; in ack mode, retransmits on `-` NAK and sends `-` on checksum mismatch up to `max_retries`. In no-ack mode, checksum mismatch returns `RSP_ERR_CHECKSUM` without emitting `-`.
- **Unsupported packets:** Empty peer reply (`$#00`) is reported explicitly as `RSP_ERR_UNSUPPORTED` (e.g., QEMU gdbstub's reply to binary `X` writes).

## Testing

Run the full RSP test suite:

```bash
bash tests/defogger/test_rsp.sh
```

This verifies:
1. `sapphire check --contracts` reports 0 contract violations, 0 `[UNPROVEN]` routines, and 0 findings on `rspcli.asm` and `mock_test.asm` (indirect transport/console callbacks carry `// advise:contract` annotations).
2. Byte-identical deterministic ELF64 assembly of `rspcli`.
3. Pure-assembly mock-peer replay of `tests/defogger/fixtures/protocols/qemu_a64_golden.rsp` (both normal reads and 1-byte split reads at every boundary), corrupted checksum NAK/retransmit, no-ack mode, RLE + escaping + overflow protection, binary `X`, `O` console packets, unavailable `xx` registers, `qRcmd`, Ctrl-C `0x03`, and bounded XML entity/depth rejections.
4. Live headless TCG QEMU integration against 4 Sapphire-built guest fixtures in `tests/defogger/fixtures/bare/`:
   - `qemu-system-x86_64` (16-bit BIOS boot sector `x86_boot.asm`)
   - `qemu-system-aarch64` (`-M virt -cpu cortex-a76`, `a64_bare.asm`)
   - `qemu-x86_64 -g` (`user_x64.asm` Linux ELF)
   - `qemu-aarch64 -g` (`user_a64.asm` Linux ELF)

## Limitations

- On QEMU TCG, watchpoints trap before the triggering store commits; stepping over a watchpoint requires removing it first (standard GDB behavior).
- `QNonStop` and reverse execution (`bs`/`bc`) depend on peer support (for example, QEMU `rr=replay` for `bs`/`bc`); peers that reply with an empty packet (`$#00`) return `RSP_ERR_UNSUPPORTED`.
