# KHD v1 — Sapphire Hardware Description Format

KHD ("Sapphire Hardware Description") is a declarative, self-relative, read-only binary table format for describing GPU/hardware devices, register files, registers, bitfields, enumerations, command-packet families, packet opcodes/bodies, and command-stream protocols.

**Key design invariants:**
- **Descriptions are Sapphire assembly.** Source descriptions are ordinary `.asm` files (using `struct`, constants, `import`, and data directives) compiled directly by `./sapphire build` into compact `.khd` binary tables. No external runtime parser (XML/YAML/JSON) is ever linked into `defogger`.
- **Self-relative, zero-pointer ABI.** Every reference inside a `.khd` image is a `u32` byte offset from the start of the image. The binary image is deterministic, position-independent, and safe to inspect in place.
- **No executable code in descriptions.** Decoders treat `.khd` bytes strictly as read-only structured data.
- **O(log n) lookup.** Register tables are sorted by `(space_id, offset)`, packet opcode tables by `(family_id, opcode)`, and enumeration slices by `value`.
- **Unknown stays unknown.** Undescribed opcodes, registers, and enum values decode as raw values with an explicit `undescribed` marker and are never guessed.
- **Generation/variant guards.** Every device, register, field, enum, packet family, packet opcode, packet body field, and protocol edge carries a `gen_mask: u32` bitmask so a single table can describe multiple hardware generations (e.g., AMD RDNA2 `gfx10.3` vs RDNA3 `gfx11`) without conflating generation-specific layouts.

---

## 1. Binary Header & Directory ABI

All integers are little-endian. All structs are defined in `tools/defogger/desc/schema.asm` with compile-time size assertions.

### `KhdHeader` (32 bytes, offset 0)

| Offset | Type | Field | Description |
|---:|---|---|---|
| 0 | `u32` | `magic` | `"KHD1"` (`0x3144484b`) |
| 4 | `u16` | `ver_major` | Format major version (`1`) |
| 6 | `u16` | `ver_minor` | Format minor version (`0`) |
| 8 | `u32` | `total_size` | Total byte length of the KHD image |
| 12 | `u32` | `flags` | Bit 0: `REGS_SORTED`, Bit 1: `OPCODES_SORTED`, Bit 2: `ENUMS_SORTED` |
| 16 | `u32` | `dir_count` | Number of `KhdDirEntry` records |
| 20 | `u32` | `dir_off` | Byte offset of directory array |
| 24 | `u32` | `str_off` | Byte offset of NUL-terminated string pool |
| 28 | `u32` | `str_size` | Byte length of string pool (must end with `0x00` if non-empty) |

### `KhdDirEntry` (16 bytes)

| Offset | Type | Field | Description |
|---:|---|---|---|
| 0 | `u32` | `kind` | Section kind (`1..9`, see below) |
| 4 | `u32` | `count` | Number of records in section |
| 8 | `u32` | `offset` | Byte offset of section start from image base |
| 12 | `u32` | `entry_size` | Byte size of each record (must match schema constant) |

Section kinds:
1. `KHD_KIND_DEVICE` (`32` bytes)
2. `KHD_KIND_SPACE` (`24` bytes)
3. `KHD_KIND_REG` (`40` bytes)
4. `KHD_KIND_FIELD` (`24` bytes)
5. `KHD_KIND_ENUM` (`16` bytes)
6. `KHD_KIND_PKT_FAMILY` (`32` bytes)
7. `KHD_KIND_PKT_OPCODE` (`40` bytes)
8. `KHD_KIND_PKT_FIELD` (`24` bytes)
9. `KHD_KIND_PROTOCOL` (`24` bytes)

---

## 2. Record Formats

### `KhdDevice` (32 bytes)
Identifies a supported GPU/chip target, its vendor/device ID, generation bitmask, default packet family, default register space, and provenance string.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `name_off` |
| 4 | `u32` | `vendor_id` (`0x1002` AMD, `0x5143` Qualcomm/Adreno) |
| 8 | `u32` | `device_id` (e.g. `0x1032`, `0x1036`, `0x1100`, `0x0700`) |
| 12 | `u32` | `gen_mask` |
| 16 | `u16` | `default_family` |
| 18 | `u16` | `default_space` |
| 20 | `u32` | `provenance_off` |
| 24 | `u32` | `desc_ver` |
| 28 | `u32` | `flags` |

### `KhdSpace` (24 bytes)
Defines an address space / register file, its base address, addressing unit (`1` = byte offset for AMD SH/CONTEXT/UCONFIG; `4` = dword index for Adreno A7xx), register width, and read-safety policy.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `space_id` |
| 4 | `u32` | `name_off` |
| 8 | `u64` | `base_addr` |
| 16 | `u16` | `addr_unit` (`1` = bytes, `4` = dwords) |
| 18 | `u16` | `word_bits` (`32`) |
| 20 | `u32` | `flags` (`SPACE_F_READ_SAFE`, `SPACE_F_LITTLE_ENDIAN`, `SPACE_F_PRIVILEGED`) |

### `KhdReg` (40 bytes)
Sorted ascending by `(space_id, offset)` for O(log n) lookup. Multiple records may share `(space_id, offset)` when distinguished by disjoint `gen_mask` values.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `space_id` |
| 4 | `u16` | `width_bits` (`32` or `64`) |
| 6 | `u16` | `access_flags` (`REG_R=1`, `REG_W=2`, `REG_RC=4`, `REG_W1C=8`, `REG_READ_EFFECT=16`, `REG_READ_SAFE=32`, `REG_RESET_KNOWN=64`) |
| 8 | `u64` | `offset` (in `space.addr_unit` units) |
| 16 | `u32` | `name_off` |
| 20 | `u32` | `gen_mask` |
| 24 | `u32` | `field_off` (byte offset to first `KhdField`, or `0`) |
| 28 | `u32` | `field_count` |
| 32 | `u64` | `reset_val` |

### `KhdField` (24 bytes)
Bitfield inside a register.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `name_off` |
| 4 | `u8` | `lsb` |
| 5 | `u8` | `width` (`1..64`) |
| 6 | `u16` | `flags` (`FLD_SIGNED=1`, `FLD_HEX=2`, `FLD_RESERVED=4`, `FLD_UNIT_BYTES=8`, `FLD_UNIT_DWORDS=16`, `FLD_UNIT_SHIFT8=32`) |
| 8 | `u32` | `gen_mask` |
| 12 | `u32` | `enum_off` (byte offset to first `KhdEnum`, or `0`) |
| 16 | `u32` | `enum_count` |
| 20 | `u32` | `reserved` |

### `KhdEnum` (16 bytes)
Sorted ascending by `value` within each enum slice.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u64` | `value` |
| 8 | `u32` | `name_off` |
| 12 | `u32` | `gen_mask` |

### `KhdPktFamily` (32 bytes)
Declarative packet header framing rule.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `family_id` |
| 4 | `u32` | `name_off` |
| 8 | `u32` | `hdr_mask` |
| 12 | `u32` | `hdr_val` |
| 16 | `u8` | `count_lsb` |
| 17 | `u8` | `count_width` |
| 18 | `i8` | `count_bias` (`+1` for AMD Type-3/Type-0, `0` for Adreno Type-4/Type-7) |
| 19 | `u8` | `opcode_lsb` |
| 20 | `u8` | `opcode_width` |
| 21 | `u8` | `flags` (`PKTF_PARITY_ODD=1`, `PKTF_AMD_NOP_3FFF=2`, `PKTF_REG_WRITE_HDR=4`, `PKTF_HEADER_ONLY=8`) |
| 22 | `u16` | `default_space` |
| 24 | `u32` | `special_nop_val` (e.g. `0xffff1000` for AMD header-only NOP) |
| 28 | `u32` | `gen_mask` |

### `KhdPktOpcode` (40 bytes)
Sorted ascending by `(family_id, opcode)` for O(log n) lookup.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `family_id` |
| 4 | `u32` | `opcode` |
| 8 | `u32` | `name_off` |
| 12 | `u32` | `gen_mask` |
| 16 | `u16` | `min_payload` |
| 18 | `u16` | `max_payload` (`0xffff` = unbounded) |
| 20 | `u32` | `flags` (`OPF_REG_WRITE=1`, `OPF_NESTED_IB=2`, `OPF_NOP=4`, `OPF_BARRIER=8`, `OPF_DRAW=16`, `OPF_DISPATCH=32`, `OPF_REG_INDEXED=64`, `OPF_IB_CHAIN=128`) |
| 24 | `u16` | `reg_space_id` |
| 26 | `u8` | `ib_addr_lo_word` |
| 27 | `u8` | `ib_addr_hi_word` |
| 28 | `u8` | `ib_size_word` |
| 29 | `u8` | `ib_size_bits` |
| 30 | `u8` | `reg_off_word` |
| 31 | `u8` | `reg_data_word` |
| 32 | `u32` | `field_off` |
| 36 | `u32` | `field_count` |

### `KhdPktField` (24 bytes)
Describes a field inside a packet payload word (or repeating word array when `PFLD_REPEAT` is set).

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `name_off` |
| 4 | `u8` | `word_idx` (0-based payload dword index) |
| 5 | `u8` | `lsb` |
| 6 | `u8` | `width` (`1..32`) |
| 7 | `u8` | `flags` (`PFLD_HEX=1`, `PFLD_SIGNED=2`, `PFLD_REPEAT=4`, `PFLD_ADDR_LO=8`, `PFLD_ADDR_HI=16`, `PFLD_REG_OFFSET=32`, `PFLD_ENUM=64`, `PFLD_FLAG_BIT=128`) |
| 8 | `u32` | `gen_mask` |
| 12 | `u32` | `enum_off` |
| 16 | `u32` | `enum_count` |
| 20 | `u32` | `reserved` |

### `KhdProtocol` (24 bytes)
Declarative command-stream state machine edge.

| Offset | Type | Field |
|---:|---|---|
| 0 | `u32` | `name_off` |
| 4 | `u32` | `family_id` |
| 8 | `u16` | `from_state` |
| 10 | `u16` | `to_state` |
| 12 | `u32` | `opcode` |
| 16 | `u32` | `gen_mask` |
| 20 | `u32` | `flags` (`KHD_PROTO_F_ALLOW_REPEAT=1`) |

---

## 3. Validation Rules (`khd_validate`)

Before any lookup or decode, `khd_validate(base, len)` verifies:
1. `len >= KhdHeader.SIZE`, `magic == "KHD1"`, `ver_major == 1`.
2. `total_size <= len` and `total_size >= KhdHeader.SIZE`.
3. `str_off + str_size <= total_size`, and if `str_size > 0`, `base[str_off + str_size - 1] == 0`.
4. Directory bounds: `dir_off + dir_count * KhdDirEntry.SIZE <= total_size`.
5. Every directory entry's `entry_size` matches the schema constant for its `kind`, and `offset + count * entry_size <= total_size` without overflow.
6. Register table sortedness: for every adjacent pair `i, i+1`, `(reg[i].space_id, reg[i].offset) <= (reg[i+1].space_id, reg[i+1].offset)`, and every register's `field_off + field_count * KhdField.SIZE <= total_size`.
7. Opcode table sortedness: for every adjacent pair `i, i+1`, `(op[i].family_id, op[i].opcode) <= (op[i+1].family_id, op[i+1].opcode)`, and every opcode's `field_off + field_count * KhdPktField.SIZE <= total_size`.

---

## 4. Generating Register Tables from `std/gpu/`

To keep a single source of truth with Sapphire's existing hardware register definitions, `tools/gpu-specgen` supports emitting deterministic, pre-sorted KHD register/field assembly tables directly from `std/gpu/*/*_regs.asm`:

```sh
# Regenerate AMD GFX10/10.3 register table from std/gpu/amd/
go run ./tools/gpu-specgen -format khd-amd-asm \
  -in std/gpu/amd/gfx10_regs.asm,std/gpu/amd/gfx10_3d_regs.asm \
  -out tools/defogger/descriptions/amd_regs_gen.asm

# Regenerate Adreno A7xx register table from std/gpu/adreno/
go run ./tools/gpu-specgen -format khd-adreno-asm \
  -in std/gpu/adreno/a7xx_cs_regs.asm,std/gpu/adreno/a7xx_3d_regs.asm \
  -out tools/defogger/descriptions/adreno_regs_gen.asm
```

The top-level KHD descriptions (`tools/defogger/descriptions/amd_pm4.asm`, `tools/defogger/descriptions/amd_perf_pm4.asm` for GFX10.3 perf/SQTT/SPM streams, and `tools/defogger/descriptions/adreno_a7xx.asm`) import these generated register tables alongside hand-authored packet family, opcode, field, enum, device, space, and protocol definitions, and compile directly with `./sapphire build`.

---

## 5. Offline PM4 Decoder (`tools/defogger/decode/pm4.asm`)

The decoder library is freestanding x86-64 Sapphire assembly (zero OS calls; caller supplies output buffer and optional IB resolver callback); `tools/defogger/decode/gfxstate.asm` also builds on KHD and `pm4.asm` for per-draw AMD GFX10.3 graphics state tracking:
- **Views:** `PM4_VIEW_SYMBOLIC` (1), `PM4_VIEW_BITFIELD` (2), `PM4_VIEW_RAW` (4), `PM4_VIEW_PROTOCOL` (8), or any bitwise combination.
- **Register-field enumerations:** `tools/gpu-specgen` carries explicit, verified register-field → enum associations from `std/gpu/*/*_regs.asm` into `KhdField.enum_off`/`enum_count` and `region enums(base)`; the decoder prints symbolic enum names (e.g. `MODE=CB_NORMAL(0x1)`, `ROP3=ROP3_COPY(0xcc)`, `THREADSIZE=THREAD128(0x1)`), leaving undescribed values as raw hex.
- **Stateful protocol checking v0:** when `PM4_VIEW_PROTOCOL` is set, `pm4_decode_stream` validates each decoded packet against the `KHD_KIND_PROTOCOL` state-machine edges via `khd_proto_step` (e.g. `CONTEXT_CONTROL`/`CLEAR_STATE` preamble ordering, `ACQUIRE_MEM`/`RELEASE_MEM` pairing, `SET_SH_REG`/`DISPATCH_DIRECT` sequencing, `INDIRECT_BUFFER` chains, and non-idle end-of-stream checks) and emits explicit `PROTOCOL_ERR:` diagnostics while incrementing `Pm4DecodeStats.proto_errs`.
- **AMD PM4:** Type-3 (with special header-only NOP `0xffff1000` handling), Type-2 filler, Type-0 register writes; `SET_SH_REG`/`SET_CONTEXT_REG`/`SET_UCONFIG_REG`/`SET_UCONFIG_REG_INDEX` register-space expansion (`0xb000`, `0x28000`, `0x30000` + `offset * 4`); RDNA2 (`gfx10.3`) vs RDNA3 (`gfx11`) generation selection via `gen_mask`.
- **Adreno A7xx PM4:** Type-4 register writes (with odd-parity checks on count and dword register index) and Type-7 opcode packets (with odd-parity checks on count and 7-bit opcode, plus reserved bit validation).
- **Nested IBs:** `INDIRECT_BUFFER` / `CP_INDIRECT_BUFFER` are only followed through a caller-supplied `resolver(ctx, gpu_va, size_bytes, out_buf)` callback, with explicit depth limit (`max_depth`) and active-VA stack cycle detection.
- **Malformed inputs:** unaligned tails, truncated payloads, parity mismatches, reserved-bit errors, and payload-length violations are reported explicitly without ever over-reading the input buffer.
