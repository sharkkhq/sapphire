# Defogger v1 — Sapphire Source Provenance Sidecar Format

Status: implemented (v1)
Endianness: little-endian throughout
Extension: `.defogger`
CLI: `sapphire build ... [--remap-path OLD=NEW]... [-g|--defogger <output.defogger>] <input.asm> -o <output>`

## 1. Design goals and invariants

1. **Post-final-pass authority.** Generated from the final emission pass after branch relaxation, `--prune` reachability compaction, and ELF64 section layout. Addresses, offsets, and sizes match the emitted binary byte-for-byte.
2. **Zero effect on emitted binaries.** Passing `-g`/`--defogger` or `--remap-path` never alters output binary bytes or default assembly behavior. Self-hosting fixed point (`s1 == s2 == s3`) is preserved.
3. **Total physical byte coverage.** Every emitted physical byte in `[0, image_size)` belongs to **exactly one** range in `RANGES`. Virtual-only reservations (`reserve`, `nobits`, address-only regions) are stored separately in `RESERVATIONS` without inventing file bytes.
4. **Image identity binding.** The header embeds the SHA-256 digest of the emitted image bytes (`image_hash`), and each file record embeds the SHA-256 digest of its source bytes (`content_hash`). Stale or mismatched sidecars and source files are detectable without trusting filenames.
5. **Deterministic, path-reproducible output.** Two runs on identical inputs produce byte-identical `.defogger` files. No host pointers, timestamps, or hash-table iteration order appear in the file. Source paths are recorded as resolved from command-line and include inputs without silent absolutization; repeatable `--remap-path OLD=NEW` (also accepted as `--remap-path=OLD=NEW`, last matching rule wins) remaps emitted paths in `-g`/`--defogger` (`FILES.path_str`, `FILES.norm_str`, and `EXP_INCLUDE` names), `--map`, `--list`, and `sapphire expand`. Consumers resolve recorded paths via a source search path (`-d`/`--source-dir <dir>` or `dir <dir>`, `.defogger` directory, and CWD) and verify `content_hash` before displaying source lines.
6. **Strict bounds-checkable parsing.** Fixed-size header, explicit table directory with byte offsets, sizes, counts, and strides, plus acyclic expansion parent indices (`parent_id < self_id`). Readers must reject truncated, overlapping, out-of-bounds, or cyclic files cleanly.
7. **Unknown stays unknown.** Unavailable columns are `0`; missing optional IDs use `0xFFFFFFFF`; contract records export declared contracts without fabricating proof status.

## 2. File structure

```text
+-----------------------------------+  offset 0
| DefoggerHeader (80 bytes)         |
+-----------------------------------+  offset 80 (header_size)
| DefoggerDirEntry[table_count]     |  32 bytes each
+-----------------------------------+  8-byte aligned
| Table payloads (8-byte aligned)   |
+-----------------------------------+  offset total_size
```

### 2.1 Header (`DefoggerHeader`, 80 bytes)

| Offset | Size | Type | Field | Semantics |
|---:|---:|---|---|---|
| `0x00` | 4 | `u8[4]` | `magic` | ASCII `"DFGR"` (`0x52474644` LE) |
| `0x04` | 2 | `u16` | `version` | Format version (`1`) |
| `0x06` | 2 | `u16` | `header_size` | Byte size of header (`80`) |
| `0x08` | 4 | `u32` | `flags` | Bit 0: `ELF_SECTIONS`, Bit 1: `GC_ENABLED`, Bit 2: `HAS_CONTRACTS`, Bit 3: `HAS_FRAMES`, Bit 4: `HAS_RELOCS`, Bit 5: `HAS_SHADERS` |
| `0x0C` | 4 | `u32` | `table_count` | Number of directory entries |
| `0x10` | 1 | `u8` | `arch` | `0 = x86`, `1 = aarch64` |
| `0x11` | 1 | `u8` | `bits` | Default bitness (`16`, `32`, `64`) |
| `0x12` | 1 | `u8` | `abi` | `0=none, 1=sysv_x64, 2=win64_x64, 3=aapcs64, 4=win64_a64, 5=darwin_a64, 6=darwin_x64` |
| `0x13` | 1 | `u8` | `out_fmt` | `0 = raw`, `1 = elf64-obj` |
| `0x14` | 4 | `u32` | `reserved0` | `0` |
| `0x18` | 8 | `u64` | `image_org` | Base address (`org` for raw; `0` for `elf64-obj`) |
| `0x20` | 8 | `u64` | `image_size` | Exact byte size of emitted image |
| `0x28` | 8 | `u64` | `total_size` | Exact byte size of this `.defogger` file |
| `0x30` | 32 | `u8[32]` | `image_hash` | SHA-256 of emitted image `[0..image_size)` |

### 2.2 Table directory (`DefoggerDirEntry`, 32 bytes)

| Offset | Size | Type | Field | Semantics |
|---:|---:|---|---|---|
| `0x00` | 4 | `u32` | `kind` | Table kind ID |
| `0x04` | 4 | `u32` | `flags` | `0` |
| `0x08` | 8 | `u64` | `offset` | Byte offset from file start (8-byte aligned) |
| `0x10` | 8 | `u64` | `size` | Byte length of table payload |
| `0x18` | 4 | `u32` | `count` | Number of entries (for `STRINGS`, byte length) |
| `0x1C` | 4 | `u32` | `entry_size` | Fixed stride in bytes (`0` for `STRINGS`) |

Table kinds:

| ID | Name | Entry size | Presence |
|---:|---|---:|---|
| `1` | `STRINGS` | `0` | Required |
| `2` | `FILES` | `48` | Required |
| `3` | `REGIONS` | `40` | Required |
| `4` | `EXPANSIONS` | `32` | Required |
| `5` | `RANGES` | `56` | Required |
| `6` | `RESERVATIONS` | `48` | Optional |
| `7` | `SYMBOLS` | `56` | Required |
| `8` | `CONTRACTS` | `96` | Optional |
| `9` | `FRAMES` | `48` | Optional |
| `10` | `SECTIONS` | `48` | Present when `out_fmt == 1` (`elf64-obj`) |
| `11` | `SHADERS` | `80` | Optional (present when GPU shaders are emitted) |
| `12` | `SHADER_RANGES` | `48` | Optional (present when `SHADERS` is non-empty) |
| `13` | `SHADER_REGS` | `32` | Optional (present when backend emits register map) |
| `14` | `SHADER_ORIGINS` | `24` | Optional (present when any `SHADER_RANGES` entry has `origin_set_count > 0`) |

Unknown table kinds with `flags == 0` may be skipped by readers. Duplicate table kinds are invalid.

## 3. Table schemas

Sentinel constants: `DFG_NONE = 0xFFFFFFFF`.

### 3.1 `STRINGS` (kind `1`)

Concatenated NUL-terminated UTF-8 strings. Offset `0` is always a NUL byte (`""`). Every string reference `u32` in other tables must satisfy `str_off < strings.size` and reach a NUL terminator before `strings.size`.

During `write_defogger_file` in `src/debug_info.asm`, string interning uses an open-addressed 32-bit FNV-1a offset hash table (`str_intern_ht`, starting at 4096 slots and doubling via `sbuf_ht_grow`) so deduplication is O(1) amortized while emitting strings strictly in first-seen deterministic order.

### 3.2 `FILES` (kind `2`, 48 bytes/entry)

Indexed by `file_id` (`0..count-1`), matching assembler module order.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `path_str` — physical file path |
| `0x04` | 4 | `u32` | `norm_str` — normalized path |
| `0x08` | 4 | `u32` | `mod_name_str` — logical module name |
| `0x0C` | 4 | `u32` | `src_size` — source file byte length |
| `0x10` | 32 | `u8[32]` | `content_hash` — SHA-256 of source bytes |

### 3.3 `REGIONS` (kind `3`, 40 bytes/entry)

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `name_str` |
| `0x04` | 4 | `u32` | `mod_id` |
| `0x08` | 4 | `u32` | `attrs` — bit 0: `ALLOC`, 1: `WRITE`, 2: `EXEC`, 3: `NOBITS`, 4: `EMITTED`, 5: `ADDR_ONLY` |
| `0x0C` | 4 | `u32` | `elf_shndx` (`DFG_NONE` in raw mode or unemitted) |
| `0x10` | 8 | `u64` | `align_v` |
| `0x18` | 8 | `u64` | `vaddr` (`address=` base for address-only regions; `0` for ELF ET_REL) |
| `0x20` | 8 | `u64` | `size` — emitted byte length (or nobits/virtual length) |

### 3.4 `EXPANSIONS` (kind `4`, 32 bytes/entry)

Parent-linked acyclic provenance DAG. Entry `0` is always the root sentinel (`parent_id = 0, kind = 0`). Every entry `i > 0` must satisfy `parent_id < i`.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `parent_id` |
| `0x04` | 2 | `u16` | `kind` |
| `0x06` | 2 | `u16` | `col` (1-based start column, `0` = unknown) |
| `0x08` | 4 | `u32` | `file_id` (`DFG_NONE` for root sentinel) |
| `0x0C` | 4 | `u32` | `line` (1-based line) |
| `0x10` | 4 | `u32` | `name_str` (construct / region / module / frame name, or `0`) |
| `0x14` | 2 | `u16` | `end_col` (1-based inclusive end column, `0` = unknown) |
| `0x16` | 2 | `u16` | `flags` |
| `0x18` | 8 | `u64` | `detail` (e.g., `region_id` or `frame_id`) |

Expansion kinds:

| Value | Name | Meaning |
|---:|---|---|
| `0` | `NONE` | Root sentinel / direct statement |
| `1` | `INCLUDE` | `include` / `import` edge |
| `2` | `REGION_EMIT` | `emit mod.region` placement site |
| `3` | `SCOPED_DO` | `do ... end` block |
| `4` | `SCOPED_LET` | `let` alias / typed binding |
| `5` | `SCOPED_IF` | `if / elif / else` lowering |
| `6` | `SCOPED_WHILE` | `while` loop lowering |
| `7` | `SCOPED_REPEAT` | `repeat ... until` lowering |
| `8` | `SCOPED_MATCH` | `match / when` lowering |
| `9` | `FRAME` | `frame save ... locals(...) ... end` lowering |
| `10` | `MECH_CALL` | Mechanical call lowering |
| `11` | `REGION_PARAM` | Parameterized `region name(params...)` instantiation |

### 3.5 `RANGES` (kind `5`, 56 bytes/entry)

Physical byte partition of `[0, image_size)`, sorted strictly ascending by `file_off`.

- In **raw mode** (`out_fmt == 0`): `section_id == 0` and `addr == image_org + file_off`, so entries are simultaneously strictly sorted by `addr`, supporting O(log N) binary search for `addr -> source`.
- In **ELF64 object mode** (`out_fmt == 1`): user section payloads have `section_id = elf_shndx` and `addr = section_relative_offset`, while container bytes (ELF header, inter-section alignment padding, `.symtab`, `.strtab`, `.rela.*`, `.shstrtab`, section header table) have `section_id = 0`, `addr = file_off`, `stmt_kind = ELF_META` (or `ALIGN_PAD`). Within any given `section_id`, entries are sorted ascending by `addr`.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 8 | `u64` | `addr` (VMA in raw; section-relative offset in ELF user sections; file offset for ELF meta) |
| `0x08` | 8 | `u64` | `file_off` (byte offset in emitted binary) |
| `0x10` | 4 | `u32` | `size` (byte length, `> 0`) |
| `0x14` | 4 | `u32` | `section_id` (`0` for raw/meta; ELF `shndx` for object sections) |
| `0x18` | 4 | `u32` | `file_id` (`DFG_NONE` for synthetic ELF meta) |
| `0x1C` | 4 | `u32` | `line` (1-based source line, `0` for synthetic) |
| `0x20` | 2 | `u16` | `col` (1-based start column, `0` = unknown) |
| `0x22` | 2 | `u16` | `end_col` (1-based inclusive end column, `0` = unknown) |
| `0x24` | 4 | `u32` | `mod_id` (`DFG_NONE` if none) |
| `0x28` | 4 | `u32` | `region_id` (`DFG_NONE` if none) |
| `0x2C` | 4 | `u32` | `expansion_id` (index into `EXPANSIONS`) |
| `0x30` | 4 | `u32` | `scope_sym_id` (enclosing label symbol index, or `DFG_NONE`) |
| `0x34` | 1 | `u8` | `stmt_kind` (`1=INSN, 2=DATA, 3=FILL, 4=ALIGN_PAD, 5=PADTO_PAD, 6=ELF_META`) |
| `0x35` | 1 | `u8` | `isa_bits` (`16`, `32`, `64`, or `0` for non-code/meta) |
| `0x36` | 2 | `u16` | `flags` — bit 0: `SUGAR`, bit 1: `MECH_CALL` |

### 3.6 `RESERVATIONS` (kind `6`, 48 bytes/entry)

Virtual-only storage (`reserve` statements, `SHT_NOBITS` regions, `address=` regions) occupying zero physical file bytes.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 8 | `u64` | `vaddr` (virtual address or section-relative offset) |
| `0x08` | 8 | `u64` | `size` (virtual byte length) |
| `0x10` | 4 | `u32` | `section_id` (`0` for raw; ELF `shndx` for `SHT_NOBITS`) |
| `0x14` | 4 | `u32` | `file_id` |
| `0x18` | 4 | `u32` | `line` |
| `0x1C` | 2 | `u16` | `col` |
| `0x1E` | 2 | `u16` | `end_col` |
| `0x20` | 4 | `u32` | `mod_id` |
| `0x24` | 4 | `u32` | `region_id` |
| `0x28` | 4 | `u32` | `expansion_id` |
| `0x2C` | 4 | `u32` | `flags` — bit 0: `NOBITS`, bit 1: `ADDR_ONLY` |

### 3.7 `SYMBOLS` (kind `7`, 56 bytes/entry)

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 8 | `u64` | `addr` (VMA in raw; section-relative offset in ELF; value for `CONST`) |
| `0x08` | 8 | `u64` | `size` (computed routine/data byte span, `0` if unknown/zero-length) |
| `0x10` | 4 | `u32` | `name_str` (unqualified symbol name) |
| `0x14` | 4 | `u32` | `qual_name_str` (`module.name` for module labels, or `name` for local/private) |
| `0x18` | 4 | `u32` | `mod_id` |
| `0x1C` | 4 | `u32` | `region_id` (`DFG_NONE` if none) |
| `0x20` | 4 | `u32` | `section_id` (`0` for raw; ELF `shndx` for object) |
| `0x24` | 4 | `u32` | `file_id` |
| `0x28` | 4 | `u32` | `line` |
| `0x2C` | 1 | `u8` | `kind` (`0=LABEL, 1=LOCAL_LABEL, 2=CONST, 3=PRIVATE_LABEL, 4=EXTERN, 5=ALIAS`) |
| `0x2D` | 1 | `u8` | `flags` — bit 0: `EXPORTED`, 1: `FUNC`, 2: `OBJECT`, 3: `WEAK`, 4: `HIDDEN` |
| `0x2E` | 2 | `u16` | `reserved` (`0`) |
| `0x30` | 4 | `u32` | `parent_sym_id` (`DFG_NONE` if none) |
| `0x34` | 4 | `u32` | `contract_id` (index into `CONTRACTS`, or `DFG_NONE`) |

### 3.8 `CONTRACTS` (kind `8`, 96 bytes/entry)

Direct export of assembler `ContractDecl` records plus enclosing region CPU tier requirements (`RG_REQS`). Register masks are physical and already reflect each contract's `advise:abi` profile; do not reinterpret them using the image ABI. Proof status is **not** fabricated here; static proof belongs to `advise` and runtime status belongs to `defogger`.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `sym_id` (index into `SYMBOLS`, or `DFG_NONE` if pruned/unplaced) |
| `0x04` | 4 | `u32` | `mod_id` |
| `0x08` | 4 | `u32` | `name_str` |
| `0x0C` | 4 | `u32` | `file_id` |
| `0x10` | 4 | `u32` | `line` |
| `0x14` | 4 | `u32` | `flags` — bit 0: `CLOB_FLAGS`, 1: `HAS_STACK_MAX`, 2: `HAS_STACK_NET`, 3: `NORETURN` |
| `0x18` | 8 | `u64` | `in_gp_mask` |
| `0x20` | 8 | `u64` | `in_vec_mask` |
| `0x28` | 8 | `u64` | `out_gp_mask` |
| `0x30` | 8 | `u64` | `out_vec_mask` |
| `0x38` | 8 | `u64` | `clob_gp_mask` |
| `0x40` | 8 | `u64` | `clob_vec_mask` |
| `0x48` | 8 | `i64` | `stack_max` (valid iff `HAS_STACK_MAX`) |
| `0x50` | 8 | `i64` | `stack_net` (valid iff `HAS_STACK_NET`) |
| `0x58` | 8 | `u64` | `req_cpu_tier` (bitmask of required CPU features from enclosing region `requires=...`) |

### 3.9 `FRAMES` (kind `9`, 48 bytes/entry)

Metadata captured from `frame save ... locals(...) ... end` blocks.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `frame_id` |
| `0x04` | 4 | `u32` | `file_id` |
| `0x08` | 4 | `u32` | `open_line` |
| `0x0C` | 4 | `u32` | `sym_id` (enclosing routine symbol, or `DFG_NONE`) |
| `0x10` | 4 | `u32` | `frame_size` |
| `0x14` | 4 | `u32` | `locals_size` |
| `0x18` | 4 | `u32` | `save_area` |
| `0x1C` | 4 | `u32` | `save_base` |
| `0x20` | 8 | `u64` | `saved_gp_mask` |
| `0x28` | 8 | `u64` | `saved_vec_mask` |

### 3.10 `SECTIONS` (kind `10`, 48 bytes/entry)

Present when `out_fmt == 1` (`elf64-obj`). Records every ELF section (`shndx >= 1`) so readers can map `(section_id, sec_rel_off)` ↔ `file_off` and observe relocation presence.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `shndx` |
| `0x04` | 4 | `u32` | `name_str` |
| `0x08` | 4 | `u32` | `sh_type` (ELF `SHT_*`) |
| `0x0C` | 4 | `u32` | `reg_id` (index into `REGIONS`, or `DFG_NONE` for synthetic ELF sections) |
| `0x10` | 8 | `u64` | `sh_flags` (ELF `SHF_*`) |
| `0x18` | 8 | `u64` | `file_offset` |
| `0x20` | 8 | `u64` | `size` |
| `0x28` | 4 | `u32` | `reloc_count` (count of `SHT_RELA` entries targeting this section) |
| `0x2C` | 4 | `u32` | `reserved` (`0`) |

**Relocations note for `elf64-obj`:** section-relative addresses in `RANGES` and `SYMBOLS` are pre-link offsets within `section_id`. When an external linker combines `.o` files into a final executable, consumers must add each section's linked VMA (`sec_vma + range.addr`) and note that bytes covered by relocations (`reloc_count > 0`) are patched by the linker.

## 4. Validation rules (reader contract)

A conforming reader MUST reject any buffer that violates any of:
1. `buf_len < 80`, `magic != "DFGR"`, `version != 1`, `header_size != 80`, `reserved0 != 0`.
2. `total_size < header_size` or `total_size > buf_len`.
3. Directory array `header_size + table_count * 32` overflows or exceeds `total_size`.
4. Any table has `offset + size` overflow, `offset + size > total_size`, duplicate `kind`, or (for fixed-stride tables) `count * entry_size != size` or `entry_size` mismatch.
5. `STRINGS` table missing, empty, or does not start/end with NUL (`0x00`).
6. Required tables (`STRINGS`, `FILES`, `REGIONS`, `EXPANSIONS`, `RANGES`, `SYMBOLS`) missing.
7. Any `EXPANSIONS` entry `i > 0` has `parent_id >= i`, or entry `0` has `parent_id != 0`.
8. Any `RANGES` entry has `size == 0`, or `file_off` is not strictly increasing / contiguous across `[0, image_size)` (when `image_size > 0`), or `file_off + size` overflows.
9. If `SHADERS` is absent, `SHADER_RANGES` and `SHADER_REGS` must be absent/empty. For each `SHADERS[i]`, `shader_id == i`, `range_start + range_count <= SHADER_RANGES.count`, and `reg_start + reg_count <= SHADER_REGS.count` (overflow-safe). Within each shader's range slice, every entry has `shader_id == i`, `byte_len > 0`, non-overlapping ascending `byte_off`, `byte_off + byte_len <= code_size`, and `origin_set_start + origin_set_count <= SHADER_ORIGINS.count`.

## 5. GPU shader provenance tables (implemented, v1 optional tables 11–14)

Emitted automatically when `-g`/`--defogger` is passed and one or more `emit <shader> as <target>` directives survive `--prune` into the output binary. Emitted GPU machine code / SPIR-V bytes are strictly byte-identical with and without `--defogger`.

### 5.1 `SHADERS` (kind `11`, 80 bytes/entry)

Indexed by `shader_id` (`0..count-1`).

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `shader_id` (`0..count-1`) |
| `0x04` | 4 | `u32` | `name_str` (`"mod.shader_name"` in `STRINGS`) |
| `0x08` | 4 | `u32` | `mod_id` (declaring module / `file_id`) |
| `0x0C` | 4 | `u32` | `emit_file_id` (`emit ... as ...` site `file_id`) |
| `0x10` | 4 | `u32` | `emit_line` (`emit ... as ...` site 1-based line) |
| `0x14` | 4 | `u32` | `emit_exp_id` (`emit ... as ...` site `EXPANSIONS` index) |
| `0x18` | 4 | `u32` | `host_range_idx` (index into host `RANGES` for the `STMT_DATA` blob) |
| `0x1C` | 1 | `u8` | `stage` (`0=compute, 1=vertex, 2=fragment`) |
| `0x1D` | 1 | `u8` | `gpu_target` (`1=shader_ir, 2=adreno_a7xx, 3=amd_rdna2, 4=amd_rdna3, 5=spirv10`) |
| `0x1E` | 2 | `u16` | `flags` (`0`) |
| `0x20` | 4 | `u32` | `code_size` (exact GPU blob byte length) |
| `0x24` | 4 | `u32` | `op_count` (portable `ShaderIrOp` count) |
| `0x28` | 4 | `u32` | `full_regs` (target VGPR / full-register footprint) |
| `0x2C` | 4 | `u32` | `const_vec4s` (target constant vec4s / LDS blocks / VS params) |
| `0x30` | 4 | `u32` | `local_x` |
| `0x34` | 4 | `u32` | `local_y` |
| `0x38` | 4 | `u32` | `local_z` |
| `0x3C` | 4 | `u32` | `range_start` (start index in `SHADER_RANGES`) |
| `0x40` | 4 | `u32` | `range_count` (entry count in `SHADER_RANGES`) |
| `0x44` | 4 | `u32` | `reg_start` (start index in `SHADER_REGS`) |
| `0x48` | 4 | `u32` | `reg_count` (entry count in `SHADER_REGS`) |
| `0x4C` | 4 | `u32` | `branch_stack` (hardware CF depth / branchstack metadata) |

### 5.2 `SHADER_RANGES` (kind `12`, 48 bytes/entry)

Per-instruction GPU byte-offset → source origin map. Within each shader's slice `[range_start, range_start + range_count)`, entries are sorted strictly ascending by `byte_off` and non-overlapping within `[0, code_size)`, supporting O(log N) lookup via `gpu_addr_to_origin`. Every decoded GPU instruction maps to either a valid source origin (`file_id != DFG_NONE && line > 0`) or an explicit compiler-generated marker (`SHRNG_FLG_GENERATED`). Merged or duplicated instructions carry `SHRNG_FLG_MERGED` (with full origin set in `SHADER_ORIGINS`) or `SHRNG_FLG_DUPLICATED` — never a fabricated single line.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `shader_id` |
| `0x04` | 4 | `u32` | `byte_off` (byte offset within shader blob) |
| `0x08` | 4 | `u32` | `byte_len` (instruction byte length, `> 0`) |
| `0x0C` | 4 | `u32` | `ir_op_idx` (`ShaderIrOp` index, or `DFG_NONE` if generated/merged) |
| `0x10` | 4 | `u32` | `file_id` (`FILES` index, or `DFG_NONE` if generated) |
| `0x14` | 4 | `u32` | `line` (1-based source line, or `0` if generated) |
| `0x18` | 2 | `u16` | `col` (1-based start column, `0` = unknown) |
| `0x1A` | 2 | `u16` | `end_col` (1-based inclusive end column, `0` = unknown) |
| `0x1C` | 4 | `u32` | `exp_id` (index into `EXPANSIONS`) |
| `0x20` | 4 | `u32` | `flags` — bit 0: `GENERATED`, 1: `MERGED`, 2: `DUPLICATED`, 3: `CONTROL_FLOW`, 4: `HAZARD_SYNC`, 5: `PADDING` |
| `0x24` | 4 | `u32` | `origin_set_start` (index into `SHADER_ORIGINS`, `0` if unused) |
| `0x28` | 4 | `u32` | `origin_set_count` (count in `SHADER_ORIGINS`, `0` for single/generated) |
| `0x2C` | 4 | `u32` | `reserved` (`0`) |

### 5.3 `SHADER_REGS` (kind `13`, 32 bytes/entry)

Maps portable IR virtual registers (`v0..v127`) and compiler-managed slots (scratch VGPRs, CF save SGPRs, uniforms) to physical GPU registers or SPIR-V SSA variable IDs over instruction byte range `[start_off, end_off)` for wave-state inspection.

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `shader_id` |
| `0x04` | 4 | `u32` | `start_off` (inclusive shader byte offset) |
| `0x08` | 4 | `u32` | `end_off` (exclusive shader byte offset) |
| `0x0C` | 2 | `u16` | `vreg` (`0..127`, or `0xFFFF` for non-vreg compiler slot) |
| `0x0E` | 1 | `u8` | `hw_class` (`0=VGPR`, `1=SGPR`, `2=IR3_FULL`, `3=IR3_CONST`, `4=SPV_VAR`) |
| `0x0F` | 1 | `u8` | `flags` — bit 0: `LIVE_RANGE`, 1: `SCRATCH`, 2: `UNIFORM`, 3: `CF_SAVE` |
| `0x10` | 4 | `u32` | `hw_reg` (hardware register index, e.g. `4+vreg` for RDNA/ir3, or SPIR-V SSA ID) |
| `0x14` | 4 | `u32` | `alias_str` (`STRINGS` offset of `let alias @ vN` name, or `0`) |
| `0x18` | 4 | `u32` | `first_ir_op` (`DFG_NONE` if whole-shader) |
| `0x1C` | 4 | `u32` | `last_ir_op` (`DFG_NONE` if whole-shader) |

### 5.4 `SHADER_ORIGINS` (kind `14`, 24 bytes/entry)

Optional origin-set pool referenced by `SHADER_RANGES[i].origin_set_start..+origin_set_count` when an instruction is merged from multiple IR ops (e.g., VOPD pairing or FMA folding).

| Offset | Size | Type | Field |
|---:|---:|---|---|
| `0x00` | 4 | `u32` | `ir_op_idx` (`DFG_NONE` if none) |
| `0x04` | 4 | `u32` | `file_id` |
| `0x08` | 4 | `u32` | `line` |
| `0x0C` | 2 | `u16` | `col` |
| `0x0E` | 2 | `u16` | `end_col` |
| `0x10` | 4 | `u32` | `exp_id` |
| `0x14` | 4 | `u32` | `reserved` (`0`) |

### 5.5 Native x86-64 reader APIs (`tools/defogger/provenance/sidecar.asm`)

- `shader_get(view, shader_id) -> Shader*`
- `shader_by_name(view, name_cstr) -> Shader*`
- `shader_by_host_addr(view, section_id, host_addr) -> Shader*`
- `gpu_addr_to_origin(view, shader_id, byte_off) -> ShaderRange*` (O(log N) binary search)
- `origin_to_gpu_offsets(view, shader_id_or_NONE, file_id, line, out_u32*, max_out) -> written`
- `gpu_reg_lookup(view, shader_id, byte_off, vreg) -> ShaderReg*`
- `gpu_origin_set_get(view, origin_idx) -> ShaderOrigin*`
