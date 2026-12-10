# Portable Assembly Migration Plan (`src/*.asm` + `std/gpu/*.asm`)

**Status: Complete.** All 20 work packages (WP0–WP20c) and the native host-build switch are merged. Every routine in `src/` and the imported `std/gpu` lowerers is written in `do portable … end` ([portable-assembly.md](portable-assembly.md)), `Makefile` selects `HOST_ABI` natively from `uname -m` (`sysv_x64` or `aapcs64`), `tests/test_selfhost.sh` proves `s1 == s2 == s3` plus cross-host byte-identity, and `advise --contracts` proves **720/720** contracts on `src/sapphire.asm` (see [Finish line](#finish-line-native-self-hosting-on-x86-64-and-aarch64) below).

The inventory, baseline numbers, and per-WP result logs below are preserved as the historical record of the migration (note that `tools/kdb` / `tests/kdb` in historical WP reports was later rebranded to `tools/defogger` / `tests/defogger`).

**Baseline commit:** `6cbdf7ec1ba7ffe84a1e97fd3f7ceecc9275f794`  
**Prebuilt AArch64 baseline image:** `./sapphire` = **427,488 bytes** (original ceiling `assert file_end - ehdr <= 448 * 1024` = 458,752 B, later raised and removed after WP16).  
**Reproducibility:** All counts below are produced by the read-only scripts in `tools/migration/` (outputs go to the gitignored `.cache/migration/`):

```bash
python3 tools/migration/census.py --json .cache/migration/census.json --summary
python3 tools/migration/report_details.py
python3 tools/migration/export_tables.py   # writes .cache/migration/routines.tsv (620 rows)
```

---

## 1. Measured Inventory

### 1.1 Headline Totals

| Scope | Files | LOC | Named Routines | Instruction Sites | Contracted | Leaf Routines (Insns) |
|---|---:|---:|---:|---:|---:|---:|
| `src/*.asm` | 26 | 98,044 | 535 | 76,890 | 21 (3.9%) | 149 (2,904) |
| `std/gpu/*.asm` (4 imported) | 4 | 11,167 | 85 | 8,475 | 85 (100%) | 46 (605) |
| **Total** | **30** | **109,211** | **620** | **85,365** | **106 (17.1%)** | **195 (3,509)** |

*Notes:* Named code ranges run from a non-local label to the next non-local label containing `>=1` instruction site (comments/strings/structs/enums/contracts excluded). `std/gpu/shader_ir.asm` is imported for types/constants only (its `region text` is not emitted by `src/sapphire.asm:2119–2121`), while `ir3.asm`, `spirv.asm`, and `rdna.asm` are emitted directly into the `sapphire` image.

### 1.2 Per-File Inventory & Classification

Full per-routine inventory (all 620 routines, one row per routine with exact register sets, construct counts, and call degrees) is in `.cache/migration/routines.tsv`.

| File | LOC | Rtns | Insns | Ctr | (a) | (b) | (c) | (d) | (e) | `x28` | `s>5` | `adr` | `csel` | `pNS` | `svc` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `src/a64_dis.asm` | 3,729 | 9 | 2,863 | 0 | 0 | 6 | 1 | 2 | 0 | 1 | 2 | 205 | 53 | 0 | 0 |
| `src/a64_enc.asm` | 7,449 | 27 | 5,599 | 0 | 4 | 14 | 2 | 7 | 0 | 3 | 6 | 195 | 16 | 0 | 0 |
| `src/a64_simd.asm` | 10,510 | 18 | 8,602 | 0 | 4 | 9 | 1 | 4 | 0 | 2 | 4 | 567 | 122 | 0 | 0 |
| `src/advise.asm` | 3,320 | 41 | 2,404 | 0 | 4 | 21 | 9 | 7 | 0 | 14 | 8 | 163 | 5 | 0 | 0 |
| `src/advise_contracts.asm` | 4,858 | 26 | 4,104 | 0 | 3 | 9 | 10 | 4 | 0 | 9 | 8 | 174 | 10 | 10 | 0 |
| `src/advise_intent.asm` | 2,025 | 10 | 1,728 | 0 | 0 | 1 | 6 | 3 | 0 | 7 | 8 | 109 | 5 | 0 | 0 |
| `src/advise_rules.asm` | 2,599 | 12 | 2,199 | 0 | 1 | 0 | 8 | 3 | 0 | 11 | 10 | 182 | 9 | 0 | 0 |
| `src/core.asm` | 5,246 | 40 | 4,270 | 6 | 7 | 21 | 11 | 1 | 0 | 25 | 9 | 155 | 7 | 0 | 0 |
| `src/core_abi.asm` | 1,611 | 7 | 1,256 | 0 | 1 | 2 | 3 | 1 | 0 | 5 | 3 | 61 | 4 | 0 | 0 |
| `src/core_decl.asm` | 3,141 | 27 | 2,599 | 0 | 3 | 5 | 16 | 3 | 0 | 16 | 14 | 77 | 24 | 0 | 0 |
| `src/core_emit.asm` | 2,972 | 16 | 2,368 | 0 | 3 | 4 | 9 | 0 | 0 | 13 | 8 | 95 | 11 | 6 | 0 |
| `src/core_gc.asm` | 1,522 | 16 | 1,166 | 0 | 0 | 9 | 7 | 0 | 0 | 6 | 5 | 2 | 1 | 24 | 0 |
| `src/debug_info.asm` | 4,009 | 32 | 3,109 | 0 | 5 | 14 | 8 | 5 | 0 | 19 | 9 | 6 | 6 | 0 | 0 |
| `src/elf64_obj.asm` | 994 | 11 | 738 | 0 | 2 | 7 | 2 | 0 | 0 | 2 | 1 | 9 | 4 | 0 | 0 |
| `src/expr.asm` | 941 | 17 | 760 | 0 | 5 | 7 | 3 | 2 | 0 | 2 | 4 | 26 | 0 | 0 | 0 |
| `src/ext.asm` | 6,934 | 74 | 5,397 | 0 | 22 | 27 | 24 | 1 | 0 | 24 | 20 | 220 | 47 | 0 | 0 |
| `src/frames.asm` | 3,476 | 24 | 2,783 | 0 | 4 | 5 | 11 | 4 | 0 | 10 | 8 | 176 | 17 | 0 | 0 |
| `src/ieee.asm` | 863 | 14 | 661 | 0 | 2 | 4 | 1 | 7 | 0 | 0 | 2 | 0 | 4 | 0 | 0 |
| `src/sapphire.asm` | 2,155 | 6 | 785 | 0 | 0 | 5 | 0 | 0 | 1 | 3 | 1 | 72 | 4 | 5 | 1 |
| `src/lexer.asm` | 1,291 | 4 | 1,080 | 0 | 0 | 2 | 1 | 1 | 0 | 1 | 2 | 13 | 0 | 0 | 0 |
| `src/shader.asm` | 4,161 | 15 | 3,365 | 0 | 5 | 4 | 6 | 0 | 0 | 4 | 4 | 56 | 2 | 2 | 0 |
| `src/sys.asm` | 1,387 | 43 | 952 | 15 | 10 | 20 | 2 | 6 | 5 | 10 | 1 | 13 | 7 | 7 | 9 |
| `src/x86_dis.asm` | 5,586 | 10 | 4,558 | 0 | 1 | 6 | 1 | 2 | 0 | 3 | 3 | 401 | 84 | 0 | 0 |
| `src/x86_enc.asm` | 9,487 | 20 | 7,594 | 0 | 2 | 14 | 3 | 1 | 0 | 5 | 4 | 162 | 69 | 0 | 0 |
| `src/x86_simd.asm` | 6,927 | 11 | 5,566 | 0 | 0 | 7 | 3 | 1 | 0 | 0 | 2 | 242 | 72 | 0 | 0 |
| `src/x86_x87.asm` | 851 | 5 | 384 | 0 | 1 | 1 | 3 | 0 | 0 | 0 | 3 | 13 | 1 | 0 | 0 |
| **`src/` subtotal** | **98,044** | **535** | **76,890** | **21** | **89** | **224** | **151** | **65** | **6** | **195** | **149** | **3,394** | **584** | **54** | **10** |
| `std/gpu/shader_ir.asm` | 815 | 24 | 290 | 24 | 14 | 9 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `std/gpu/adreno/ir3.asm` | 2,787 | 28 | 2,084 | 28 | 1 | 25 | 2 | 0 | 0 | 1* | 2 | 0 | 11 | 1 | 0 |
| `std/gpu/amd/rdna.asm` | 2,524 | 16 | 1,907 | 16 | 4 | 11 | 1 | 0 | 0 | 1* | 1 | 0 | 61 | 4 | 0 |
| `std/gpu/spirv.asm` | 5,041 | 17 | 4,194 | 17 | 8 | 4 | 3 | 2 | 0 | 0 | 4 | 3 | 39 | 1 | 0 |
| **`std/gpu/` subtotal** | **11,167** | **85** | **8,475** | **85** | **27** | **49** | **7** | **2** | **0** | **2*** | **7** | **3** | **111** | **6** | **0** |

*Legend:* `Ctr` = routines with `contract` block; `x28` = routines referencing `x28` (`*` in `ir3.asm:686` and `rdna.asm:692` `x28` is a callee-saved GP, not `State*`); `s>5` = routines using `>5` of `x19..x27`; `pNS` = non-SP `ldp`/`stp`.

### 1.3 Physical Register Usage (`src/*.asm`, 535 Routines)

| Role Group | Physical Regs | Portable Mapping | Routines Using Each Reg |
|---|---|---|---|
| Volatile args/rets | `x0..x5` | `abi.arg0..arg5` / `abi.ret0..ret1` | `x0`:520, `x1`:479, `x2`:410, `x3`:350, `x4`:317, `x5`:260 |
| Volatile scratch | `x9..x10` | `abi.t0..t1` | `x9`:115, `x10`:87 |
| Preserved (available w/ pin) | `x19..x23` | `abi.s0..s4` | `x19`:347, `x20`:309, `x21`:248, `x22`:219, `x23`:165 |
| Preserved (pin conflict) | `x24` | `abi.s5` (**unavailable on `sysv_x64` when `r15` is pinned**) | `x24`:149 |
| Pinned global state | `x28` | `pin state @ sysv_x64:r15, aapcs64:x28` | `x28`:195 direct (342 transitive) |
| Leftover volatile | `x6..x8` | none (remap or spill) | `x6`:212, `x7`:159, `x8`:122 |
| Leftover volatile | `x11..x18` | none (remap or spill) | `x11`:68, `x12`:44, `x13`:31, `x14`:24, `x15`:20, `x16`:5, `x17`:5, **`x18`:0** |
| Leftover preserved | `x25..x27` | none (explicit `frame locals(...)` spills) | `x25`:111, `x26`:98, `x27`:81 |
| Frame/Link | `x29`, `x30` | `abi.lr` (`frame save`) | `x29`:366, `x30`:366 (**0 non-prologue uses** of either) |
| Stack pointer tricks | `sp` | `frame locals(...)` + `addr_stack` | **1,781 sites in 128 routines**: 426 dynamic push (`str [sp,-16]!`), 392 dynamic pop (`ldr [sp],16`), **817** `add xN, sp, K`, **146** `mov xN, sp` |

### 1.4 Native-Only & Non-Core Construct Counts

| Construct | `src/` | `std/gpu/` | Total | Notes / Examples |
|---|---:|---:|---:|---|
| `adr` / `adrp` | 3,394 | 3 | 3,397 | `src/`: 2,431 global data/str, 957 local data, 6 fn ptrs (`src/expr.asm:506–536`) |
| `ldp` / `stp` (SP frame) | 3,011 | 30 | 3,041 | Replaced by `frame save ... align 16` |
| `ldp` / `stp` (non-SP) | 54 | 6 | 60 | Struct field pairs (`src/sys.asm:408`, `src/core_gc.asm`, `src/advise_contracts.asm`) |
| 32-bit `wN` ops | 2,459 | 4,039 | 6,498 | Covered by `name:32` |
| 3-op ALU (`dst != src1`) | 2,052 | 338 | 2,390 | 65 of these have `dst == src2` (cannot naively emit `d = a; d op= b`) |
| Flags consumers (total) | 1,369 | 144 | 1,513 | `csel/cset`, `tst`, `cmn`, `adds/subs/adc/sbc/negs`, multi-branch `b.<cc>`, `do` `flags.*` |
| Logical immediates (`and/orr/eor #k`) | 1,080 | 140 | 1,220 | Not in current portable core (`docs/portable-assembly.md:38–39`) |
| Shifted ALU (`add d,a,b,lsl k`) | 803 | 120 | 923 | 0 shifted-mem mismatches (all indexed mem scales match access width) |
| Large immediates (`movz/k/n/i`, `>4095`) | 757 | 173 | 930 | Handled by explicit `movi @d, val` |
| `csel` / `cset` / `cinc` | 584 | 111 | 695 | Conditional select/set |
| Bitfield / misc ALU | 552 | 1 | 553 | `ubfx`:228, `madd`:189, `bic`:64, `neg`:23, `mvn`:16, `msub`:12, `ror`:11, `sxtw`:7, `sxtb`:2, `sxth`:1 |
| `xzr` / `wzr` operand | 311 | 45 | 356 | Zero stores / compares |
| `tbz` / `tbnz` | 216 | 0 | 216 | Bit-test branches |
| Variable shifts (`lsl/lsr/asr reg`) | 151 | 6 | 157 | x86-64 requires count in `rcx`/`cl` |
| Pre/post-indexed non-SP mem | 119 | 0 | 119 | `ldr x6, [x0], 8` (`src/sys.asm:461`), `strb w7, [x2, -1]!` (`src/sys.asm:215`) |
| `asr` (arithmetic right shift) | 38 | 0 | 38 | Constant or register; no portable spelling yet |
| Carry-chain ALU (`adds/subs/adc/sbc/negs`) | 30 | 0 | 30 | `adds`:4, `subs`:11, `adc`:4, `sbc`:9, `negs`:2 (`ieee.asm`, `expr.asm`, `a64_enc.asm`, `lexer.asm`, `core_decl.asm`, `advise.asm`) |
| `udiv` / `sdiv` / `umulh` / `clz` | 21 | 0 | 21 | `udiv`:14, `sdiv`:2, `umulh`:3, `clz`:2 (`rbit`/`rev`: 0) |
| `svc` (Linux syscalls) | 10 | 0 | 10 | 6 routines total (table below) |
| Indirect calls (`blr`) | 2 | 0 | 2 | **Only** `src/expr.asm:453,478` (`parse_bin`); **0** `br` jump tables, **0** vtables |
| NEON / FP | 0 | 0 | **0** | None anywhere in `src/` or `std/gpu/` |

### 1.5 All Syscall Sites (10 Sites, 6 Routines)

| Site | Routine | Syscall | `std/abi/linux.asm` (A64 / x64) |
|---|---|---|---|
| `src/sapphire.asm:942` | `_start` | `SYS_MMAP` | 222 / 9 |
| `src/sys.asm:103` | `exit` | `SYS_EXIT` | 93 / 60 |
| `src/sys.asm:145` | `write_fd` | `SYS_WRITE` | 64 / 1 |
| `src/sys.asm:299`, `:318`, `:333`, `:346` | `read_file` | `SYS_OPENAT`, `SYS_READ`, `SYS_CLOSE` (×2) | 56/257, 63/0, 57/3 |
| `src/sys.asm:370`, `:382` | `write_file` | `SYS_OPENAT`, `SYS_CLOSE` | 56/257, 57/3 |
| `src/sys.asm:400` | `out_overflow_fatal` | `SYS_WRITE` | 64 / 1 |

### 1.6 Call Graph Structure

- **Cross-file edges:** 5,184 call edges across 145 file pairs.
- **File-level SCCs (bottom-up):**
  - **Tier 0 (pure leaves):** `src/sys.asm`, `std/gpu/shader_ir.asm`, `std/gpu/adreno/ir3.asm`, `std/gpu/amd/rdna.asm`, `std/gpu/spirv.asm`.
  - **Tier 1:** `{src/ieee.asm, src/lexer.asm}` (mutual 2-file cycle, calls only `sys.asm`).
  - **Tier 2 (23-file SCC):** `src/core*.asm`, `src/expr.asm`, `src/ext.asm`, `src/frames.asm`, `src/shader.asm`, `src/debug_info.asm`, `src/elf64_obj.asm`, `src/a64_*.asm`, `src/x86_*.asm`, `src/advise*.asm`, `src/sapphire.asm`. Note `src/sapphire.asm` is pulled into this SCC solely by two lookup calls from `src/core_decl.asm:677,732` (`sapphire.lookup_abi_tag`, `sapphire.lookup_gpu_tag`); moving or porting those two tiny helpers first decouples `sapphire.asm` cleanly.
- **Entry points into `std/gpu/`:** `src/shader.asm:3536` (`ir3_lower_shader_ir_prov`), `:3590` (`spirv_lower_shader_ir_prov`), `:3648` (`rdna_lower_shader_ir_prov`).

---

## 2. Interface Inventory (Internal Calling Conventions)

| Convention Deviation | Count | Impact on Portable Roles | Required Change |
|---|---:|---|---|
| **>6 GP arguments** (`x6`/`x7`) | **32** (`31 src/`, `1 gpu/`) | Portable roles stop at `abi.arg5` (6 GP args) | Caller-owned parameter record struct in `frame locals(...)`, pass pointer in `abi.arg0..arg5` |
| **Non-ABI input register** (`x10`) | **1** (`src/frames.asm:1013–1016`) | `parse_open_portable` sets `x10 = 1` and falls through into `parse_open_impl` (which also takes `x0..x7`) | Replace fall-through with explicit parameter-record field `is_portable` |
| **2-register return** (`x0, x1`) | **44** | Expressible via `abi.ret0, abi.ret1` | Mind `ret1`/`arg1` (A64) vs `ret1`/`arg2` (x64) overlap; use `assert_distinct` where needed |
| **>2-register or non-`x0/x1` return** | **24** | No `abi.ret2..ret5` roles exist | Caller-owned out-struct pointer passed as an argument (`mem64[out + Field] = ...`) |
| **Flags as return value** | **0** | None | None |
| **Implicit `State*` in `x28`** | **195 direct / 342 transitive** | `pin state @ sysv_x64:r15, aapcs64:x28` | Reserve `state` globally; `ir3.asm:686` & `rdna.asm:692` must stop using `x28`/`r15` as a general callee-saved GP |

### 2.1 Complete List of `>6`-Argument Routines (32 + 1 Fall-Through)

| Routine (`file:line`) | In Regs | Callers | Routine (`file:line`) | In Regs | Callers |
|---|---|---:|---|---|---:|
| `src/advise.asm:944` `push_finding` | `x0..x7` | 27 | `src/debug_info.asm:1845` `record_shader_emit` | `x0..x7` | 1 |
| `src/advise_contracts.asm:1050` `print_contract_line` | `x0..x6` | 8 | `src/elf64_obj.asm:206` `push_sym` | `x0..x6` | 8 |
| `src/core.asm:1449` `define_user_label` | `x0..x6` | 2 | `src/expr.asm:439` `parse_bin` | `x0..x6` | 6 |
| `src/core.asm:1686` `parse_include_ex` | `x0..x7` | 2 | `src/ext.asm:1102` `ext_emit_load` | `x0..x7` | 1 |
| `src/core.asm:4779` `parse_data_stmt` | `x0..x7` | 1 | `src/ext.asm:1230` `ext_emit_store` | `x0..x7` | 1 |
| `src/core.asm:4935` `parse_float_data_stmt` | `x0..x7` | 1 | `src/ext.asm:3866` `ext_record_match_arm` | `x0..x6` | 3 |
| `src/core_abi.asm:73` `parse_contract_reg_list` | `x0..x7` | 3 | `src/ext.asm:5535` `parse_do_block` | `x0..x6` | 1 |
| `src/core_abi.asm:300` `parse_contract_decl` | `x0..x6` | 1 | `src/frames.asm:316` `emit_a64_pair` | `x0..x6` | 8 |
| `src/core_abi.asm:1289` `parse_dll_import` | `x0..x7` | 1 | `src/frames.asm:1016` `parse_open_impl` | `x0..x7, x10` | 1 |
| `src/core_decl.asm:914` `add_const_int` | `x0..x7` | 6 | `src/frames.asm:2157` `try_expand_mech_insn` | `x0..x6` | 4 |
| `src/core_decl.asm:1038` `parse_struct_decl` | `x0..x7` | 1 | `src/shader.asm:501` `sh_eval_const` | `x0..x7` | 11 |
| `src/core_decl.asm:1597` `parse_enum_decl` | `x0..x7` | 1 | `src/shader.asm:536` `sh_push_op` | `x0..x6` | 25 |
| `src/core_decl.asm:1786` `record_assert` | `x0..x7` | 2 | `src/shader.asm:3692` `emit_as` | `x0..x7` | 1 |
| `src/core_decl.asm:2499` `bind_region_params` | `x0..x6` | 1 | `src/x86_simd.asm:140` `apply_rm_op` | `x0..x6` | 34 |
| `src/core_emit.asm:1445` `record_match_case` | `x0..x6` | 3 | `src/x86_x87.asm:21` `emit_mem_x87` | `x0..x7` | 1 |
| `src/core_gc.asm:328` `open_chunk` | `x0..x6` | 5 | `std/gpu/shader_ir.asm:433` `shir_init` | `x0..x6` | 0 |
| `src/debug_info.asm:1074` `record_elf_layout` | `x0..x6` | 1 | | | |

### 2.2 Complete List of `>2`-Register / Non-`x0,x1` Return Routines (24)

| Return Shape | Count | Routines (`file:line`) |
|---|---:|---|
| `x0..x5` (6 regs) | 1 | `src/ext.asm:2337` `ext_parse_mem_access` |
| `x0..x4` (5 regs) | 3 | `src/a64_enc.asm:875` `parse_lse_mnem`, `src/core.asm:1681` `parse_include`, `src/core_decl.asm:2774` `parse_region_attrs` |
| `x0..x3` (4 regs) | 4 | `src/a64_enc.asm:1015` `encode_bitmask`, `src/core.asm:806` `resolve_sym`, `src/core_abi.asm:850` `abi_resolve_role`, `src/expr.asm:543` `eval` |
| `x0..x2` (3 regs) | 14 | `a64_simd.asm:908,1255,1272`, `advise_intent.asm:265`, `core.asm:1571`, `core_abi.asm:9`, `core_decl.asm:135,2357`, `debug_info.asm:1944`, `frames.asm:1867,2116`, `shader.asm:501,3416`, `x86_enc.asm:2499` |
| `x0, x4` / `x0, x1, x4` | 2 | `src/core.asm:667` `try_eval_region_param`, `src/x86_dis.asm:183` `decode_modrm_str` |

---

## 3. Classification Per Routine

Mutually exclusive primary classes (highest-friction class wins; secondary overlap noted):

- **(a) Mechanical:** Uses only mapped portable roles (`x0..x5`, `x9..x10`, `x19..x23`, `x28`, SP prologue/epilogue), `<=6` args, no native-only constructs, no 3-op/shifted/bitfield/adr/csel/non-SP-pair rewrites. **Expected AArch64 delta: 0 B** (byte-identical on leaves; `0..+8 B` if `frame save` changes an odd save count).
- **(b) Register remap / local rewrite:** Fits `<=5` preserved regs and `<=6` args with no hard native ops, but remaps leftover volatiles (`x6..x8`, `x11..x17`, `x24`) or rewrites `adr`, `csel`, 3-op ALU, shifted ALU, `tbz`, bitfields, non-SP pairs, or large/logical immediates.
- **(c) Explicit spills / parameter records:** Uses `>5` preserved regs (`x19..x27` count `>5`), `>6` args, or SP tricks (`dyn_push/pop`, stack-buffer address), with no hard native ops.
- **(d) Needs native arms:** Contains `>=1` ISA-specific construct (`udiv`/`sdiv`/`umulh`/`clz`, carry chains `adds`/`subs`/`adc`/`sbc`/`negs`, `blr`, `var_shift`, `asr`). **Crucial density measurement:** across the 65 class-(d) routines in `src/` (36,656 total insns), only **242 instruction sites (0.66% of class-(d) insns; 0.31% of all `src/`)** are actual native-arm instructions (`var_shift`:151, `asr`:38, `carry_flags`:30, `div_mulh_clz`:21, `blr`:2); 38 of the 65 routines also need spills/param records.
- **(e) Host spine:** `_start` / ELF64 header / Linux `svc` wrappers.

### 3.1 Totals by Class

| Class | `src/` Routines | `src/` Insns (%) | `std/gpu/` Routines | `std/gpu/` Insns (%) | Expected AArch64 Byte Delta |
|---|---:|---:|---:|---:|---|
| **(a) Mechanical** | 89 | 1,602 (2.1%) | 27 | 326 (3.8%) | **0 B** (leaves byte-identical) |
| **(b) Register remap** | 224 | 7,238 (9.4%) | 49 | 761 (9.0%) | `+2%..+6%` (+0.6–1.8 KiB) |
| **(c) Spills / paramrec** | 151 | 30,637 (39.8%) | 7 | 5,842 (68.9%) | `+5%..+10%` (+6–12 KiB) |
| **(d) Native arms** | 65 | 36,656 (47.7%) | 2 | 1,546 (18.2%) | `+5%..+10%` (+7–14 KiB; 242 native sites) |
| **(e) Host spine** | 6 | 757 (1.0%) | 0 | 0 (0.0%) | `~0 B` (x64 in inactive `if_arch` arm) |
| **Total** | **535** | **76,890 (100%)** | **85** | **8,475 (100%)** | **~+24 KiB (+7.8% of code) w/ `addr.near`** |

### 3.2 AArch64 Byte-Delta Budget Components (`src/` baseline ≈ 300.4 KiB code / 427.5 KiB ELF)

| Growth Driver | Measured Sites | Est. AArch64 Delta | Mitigation |
|---|---:|---:|---|
| `adr` → 2-insn `addr` | 3,394 | `+13.3 KiB` | **0 B** if `addr.near` recipe lands before WP1 |
| Excess callee-saved spills (`>5` of `x19..x27`) | 435 regs across 149 rtns | `~+10.2 KiB` | Static `frame locals(...)` (also reclaims ~818 `dyn_push/pop` insns) |
| 3-op ALU (`dst != src1` → `d=a; d op= b`) | 2,052 | `+8.0 KiB` | Exact 2-op; keep hot loops tight |
| Shifted ALU (`add d,a,b,lsl k`) | 803 | `+3.1 KiB` | Explicit shift + op |
| `tbz/tbnz` + `pre/post-idx` + `non-SP pairs` | 216 + 119 + 54 | `+1.5 KiB` | Explicit bit-test / increment / pair split |
| **Projected total (with `addr.near`)** | | **~+23–28 KiB (+5.5–6.5% ELF)** | **Fits 448 KiB ceiling tightly; raise assert to `512 * 1024`** |

---

## 4. Dependency-Respecting Work Packages

Each package is sized for one agent (~1–4k LOC or one call-connected slice), ordered bottom-up from leaves and the host spine.

### Per-Package Acceptance Gate (Mandatory for Every WP)
1. **AArch64 fixed point:** `make sapphire && make test-selfhost` (`s1 == s2 == s3`) + full `make test` green.
2. **Recorded AArch64 deltas:** exact image byte delta (`wc -c sapphire`), routine byte delta (0 B required for class-(a) leaves), and median self-compile wall time (`hyperfine` or 5-run median) recorded in the PR.
3. **Differential execution (`tests/difftest/`):** every ported routine in the WP has a vector driver run on both `--target aapcs64` and `--target sysv_x64` (diffing return values, output buffers, and preserved registers), plus **reference mode** diffing the original AArch64 routine against its portable conversion.
4. **Strict contracts:** `sapphire check --target aapcs64 --contracts` and `--target sysv_x64 --contracts` report `PROVEN` (0 findings) for all ported routines.
5. **Seed parity:** any new portable syntax/recipe used by a WP must pass `make test-seed-portable` (C17 seed == self-hosted assembler on both ABIs) **before** `src/` adopts it.

### Sequence (20 Work Packages)

| WP | Scope (Files / Slice) | LOC | Rtns | Insns | Dependencies | Key Friction |
|---|---|---:|---:|---:|---|---|
| **WP0** | **Prereqs:** Seed parity (M1+M2+`pin`), `addr.near`, `addr_stack`, `tail_invoke`, `invoke_ind`; raise `src/sapphire.asm:2155` assert to `512*1024` | — | — | — | None | Blocks all `src/` edits |
| **WP1** | **Host spine + `src/sys.asm`** (`sapphire.asm` ELF header/`_start`/`pin state` + all 43 `sys.asm` routines + `lookup_abi/gpu_tag`) | 2,150 | 49 | 1,737 | WP0 | 10 `svc` sites, 6 `udiv`/pre-idx, `write_dec` stack buf |
| **WP2** | **`src/ieee.asm` + `src/lexer.asm`** (Tier-1 SCC) | 2,154 | 18 | 1,741 | WP1 | `clz`(2), `umulh`(2), carry chains(5) in native arms |
| **WP3** | **`src/expr.asm`** (expression parser + evaluator) | 941 | 17 | 760 | WP1, WP2 | Only 2 `blr` sites (`:453,:478`), 6 `adr` fn ptrs, `parse_bin` 7 args, `eval` 4 rets + carry chain |
| **WP4** | **`std/gpu/shader_ir.asm` + `std/gpu/adreno/ir3.asm`** | 3,602 | 52 | 2,374 | WP0 | Lift `if_arch aarch64`; remove `x28` GP use in `ir3.asm:686`; already 100% contracted |
| **WP5** | **`std/gpu/amd/rdna.asm`** | 2,524 | 16 | 1,907 | WP4 | Remove `x28` GP use in `rdna.asm:692`; 61 `csel` |
| **WP6** | **`std/gpu/spirv.asm`** | 5,041 | 17 | 4,194 | WP4 | 4 `s>5` routines, 2 `var_shift` sites |
| **WP7** | **`src/elf64_obj.asm` + `src/core_gc.asm`** | 2,516 | 27 | 1,904 | WP1 | 24 non-SP pairs (`core_gc`), 2 `>6`-arg routines (`push_sym`, `open_chunk`) |
| **WP8** | **`src/debug_info.asm`** | 4,009 | 32 | 3,109 | WP1, WP7 | `sha256_compute` (`ror`/`mov x0,sp`), 2 `>6`-arg, 1 3-ret |
| **WP9** | **`src/core_abi.asm` + `src/core_decl.asm`** | 4,752 | 34 | 3,855 | WP1–WP3 | 8 `>6`-arg, 5 `>2`-ret, 17 `s>5` routines |
| **WP10** | **`src/core_emit.asm`** | 2,972 | 16 | 2,368 | WP7–WP9 | 0 native arms; 9 `s>5`, 6 non-SP pairs, `record_match_case` 7 args |
| **WP11** | **`src/core.asm`** | 5,246 | 40 | 4,270 | WP9, WP10 | 4 `>6`-arg, 4 `>2`-ret, 1 `udiv` (`fmt_mod_disambig`) |
| **WP12** | **`src/frames.asm`** | 3,476 | 24 | 2,783 | WP9, WP11 | `parse_open_impl` (`x10` fall-through + 8 args), `try_expand_mech_insn` (1,071 insns) |
| **WP13** | **`src/ext.asm`** (split in 2 sub-batches: helpers/emit + parser/portable) | 6,934 | 74 | 5,397 | WP11, WP12 | 4 `>6`-arg, `ext_parse_mem_access` 6-reg return, 20 `s>5` |
| **WP14** | **`src/shader.asm`** | 4,161 | 15 | 3,365 | WP4–WP6, WP11 | 0 native arms; 3 `>6`-arg, 2 3-ret, calls `gpu_ir3`/`gpu_spv`/`gpu_rdna` |
| **WP15** | **`src/x86_x87.asm` + `src/x86_dis.asm`** | 6,437 | 15 | 4,942 | WP1, WP11 | 414 `adr`, 85 `csel`, `decode_modrm_str` (`x0,x1,x4` ret) |
| **WP16** | **`src/x86_enc.asm`** | 9,487 | 20 | 7,594 | WP3, WP11 | 1 `d_native_arms` (`encode_stmt` 3-ret), 162 `adr`, 69 `csel` |
| **WP17** | **`src/x86_simd.asm`** | 6,927 | 11 | 5,566 | WP15, WP16 | `apply_rm_op` (7 args, 34 callers), 242 `adr`, 72 `csel` |
| **WP18** | **`src/a64_dis.asm` + `src/a64_enc.asm`** (split by file) | 11,178 | 36 | 8,462 | WP3, WP11 | 400 `adr`, 9 `d_native_arms` (`udiv`/`sdiv`/`asr`/`sbc`/`negs`), `parse_lse_mnem` 5-ret |
| **WP19** | **`src/a64_simd.asm`** | 10,510 | 18 | 8,602 | WP18 | 567 `adr`, 122 `csel`, 4 `d_native_arms`, 3 3-ret |
| **WP20** | **`src/advise*.asm`** (`advise`+`rules`+`intent` [7.9k] then `advise_contracts` [4.9k]) + **x86-64 self-host flip** | 12,802 | 89 | 10,435 | WP1–WP19 | `push_finding` (8 args, 27 callers), `print_contract_line` (7 args), 34 `s>5`, `addr_stack` heavy |

*Note:* WP13, WP16, WP18, WP19, WP20 can each be split cleanly along routine boundaries into 2–3 ~3k-LOC PRs without breaking dependencies.

---

## 5. End-State Build & Verification

### 5.1 Host Selection in `Makefile`
Replace `HOST_ABI ?= aapcs64` (`Makefile:4`) with automatic host detection (still overridable via `make HOST_ABI=...`):

```makefile
UNAME_M := $(shell uname -m)
ifeq ($(UNAME_M),x86_64)
  HOST_ABI ?= sysv_x64
else ifeq ($(UNAME_M),aarch64)
  HOST_ABI ?= aapcs64
else
  $(error Unsupported host architecture: $(UNAME_M))
endif
```

### 5.2 x86-64 Host Spine (`src/sapphire.asm` + `src/sys.asm`)
1. **Arch gate (`src/sapphire.asm:4–7`):** allow `if_arch aarch64` and `elseif_arch x86` (`bits 64`).
2. **Global pin:** `pin state @ sysv_x64:r15, aapcs64:x28` declared at top of `src/sapphire.asm`.
3. **ELF64 header (`src/sapphire.asm:25`):** `if_arch aarch64` → `word elf.EM_AARCH64`, `elseif_arch x86` → `word elf.EM_X86_64`. Same `org 0x400000`, single `PT_LOAD` (`PF_R | PF_X`).
4. **`_start` (`src/sapphire.asm:929–965`):**
   - Linux x86-64 entry stack matches AArch64: `[rsp]` = `argc`, `rsp + 8` = `argv`.
   - `mmap(0, ARENA_SIZE, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)`: `rax=9`, `rdi=0`, `rsi=ARENA_SIZE`, `rdx=3`, `r10=0x22` (note `r10`, not `rcx`!), `r8=-1`, `r9=0`, `syscall`; check `rax > -4096` (unsigned `cmp rax, -4096; ja .oom`); `mov r15, rax` (initializes `pin state`).
   - Align `rsp` to 16 bytes before first `call` (`and rsp, -16`).
5. **Syscall wrappers (`src/sys.asm`):** `std/abi/linux.asm:247–281` already defines all 6 x86-64 syscall numbers (`SYS_READ=0`, `SYS_WRITE=1`, `SYS_CLOSE=3`, `SYS_MMAP=9`, `SYS_EXIT=60`, `SYS_OPENAT=257`). Wrap the 5 syscall routines (`exit`, `write_fd`, `read_file`, `write_file`, `out_overflow_fatal`) with thin `if_arch` syscall arms accounting for x86-64 `r10` (arg3) and `rcx`/`r11` clobber.

### 5.3 End-State Verification Matrix
1. **Native x86-64 fixed point (`HOST_ABI=sysv_x64`):** `bootstrap/sapphire` (stage 0) → `s1` → `s2` → `s3`; assert `cmp s1 s2 && cmp s2 s3`, `readelf -h s2` shows `Machine: Advanced Micro Devices X86-64`, executed natively with zero emulation.
2. **AArch64 fixed point (`HOST_ABI=aapcs64`):** `bootstrap/sapphire` → `s1` → `s2` → `s3`; assert `cmp s1 s2 && cmp s2 s3`, `readelf -h s2` shows `Machine: AArch64` (native on AArch64 host, or explicitly recorded as `EMULATED` under `qemu-aarch64` on x86-64 CI).
3. **Cross-host output identity:** run both `sapphire_x64` and `sapphire_a64` on identical inputs and `cmp` byte-for-byte:
   - `src/sapphire.asm` under `--target sysv_x64` and `--target aapcs64` (cross-compiled self-host identity!)
   - `tests/test_isa_x86_gp.sh`, `test_isa_x86_simd.sh`, `test_isa_a64_base.sh`, `test_isa_a64_fpsimd.sh`
   - `--emit obj` (`test_obj.sh`), GPU lowerers (`test_gpu.sh`: ir3, RDNA2/3, SPIR-V), `dis` outputs, and `check --contracts` outputs.

---

## 6. Risks & Open Language Gaps

Measured constructs absent from [portable-assembly.md](portable-assembly.md) that recur often enough to justify a bounded, explicit recipe (no compiler-like selection or hidden temps):

| Priority | Gap | Measured Count | Examples (`file:line`) | Bounded Recipe (No Compiler Drift) |
|---|---|---:|---|---|
| **P0** | **`addr.near @d, sym`** | **3,397** (`3,394 src/`, `3 gpu/`) | `src/sapphire.asm:971`, `src/x86_dis.asm` (401), `src/a64_simd.asm` (567) | 1 insn on both: `adr Xd, sym` (A64, ±1 MiB range check) vs `lea d, [rel sym]` (x64). Saves **+13.3 KiB** on A64. |
| **P0** | **`addr_stack @d, frame.<slot>`** | **963** (`817 add` + `146 mov`) | `src/advise.asm:129`, `src/advise_contracts.asm:245–246`, `src/debug_info.asm:541` | 1 insn on both: `add Xd, sp, off` (A64) vs `lea d, [rsp + off]` (x64), checked within `[0, outargs+locals)`. Eliminates 963 `if_arch` arms. |
| **P1** | **Logical immediates (`&= k`, `\|= k`, `~= k`)** | **1,220** (`1,080 src/`, `140 gpu/`) | `src/sys.asm:108` (`and x0,x0,~7`), `src/sys.asm:483` (`and x0,x0,0xff`) | Accept literal `k` iff directly encodable on **both** targets (x64 signed `imm32` AND A64 `encode_bitmask`); else hard error (`movi` + reg op). |
| **P1** | **Low-half `*=`, unary `-`/`~`, `>>>=` (ASR), `sxt*`** | **~150+** (`asr`:38, `neg`:23, `mvn`:16, `sxt*`:10, `mul`) | `src/sys.asm:207` (`neg`), `src/a64_dis.asm:55` (`asr`) | 1:1 Tier-A forms (`d *= s`, `d = -d`, `d = ~d`, `d >>>= k` for `1..width-1`). Cuts 10+ `d_native_arms` routines. |
| **P2** | **`tail_invoke label` & `invoke_ind @r`** | tail `b` + **2** `blr` | `src/sys.asm:125` (`b exit`), `src/expr.asm:453,478` (`blr x23`) | 1:1: `b L`/`jmp L` and `blr Xr`/`call r` (only outside `frame`, or with explicit frame contract). |
| **Defer** | `csel/cset` (695), `ubfx` (228), `tbz/tbnz` (216), `madd` (189), `var_shift` (157) | 1,485 | `src/a64_simd.asm`, `src/x86_enc.asm` | **Do not add to core.** Rewrite with explicit `if`/shifts or keep in targeted `if_arch` arms if profiling shows a regression. |

### Key Project Risks
1. **Image size (ceiling removed after WP16 by owner decision; size is now tracked per WP only):** Earlier note — **448 KiB binary assert (`src/sapphire.asm:2155`):** Current image is 427.5 KiB (31.3 KiB headroom). Even with `addr.near`, projected AArch64 growth is ~23–28 KiB. Raise the assert to `512 * 1024` in WP0 and track cumulative byte delta every WP.
2. **Register pressure in 149 `s>5` routines (81%+ of `src/` insns):** With `pin state @ r15`, `sysv_x64` has only 5 callee-saved GP roles (`s0..s4`, using `rbp` as general GP without a frame pointer). Spilling 1–4 cold values to `frame locals(...)` is straightforward, but any routine that accidentally aliases `abi.ret0/arg0` or `abi.ret1/arg1..arg2` must be caught by `assert_distinct` + `tests/difftest/`.
3. **Seed parity lag:** `bootstrap/` (C17) assembles stage 0. Every new recipe (`pin`, `addr.near`, `addr_stack`, logical immediates) must land in both `src/` and `bootstrap/` with `test-seed-portable` green before `src/` uses it.
4. **GPU lowerer `x28` collision (`ir3.asm:686`, `rdna.asm:692`):** Both currently save/use `x28` as a normal callee-saved GP. Porting them in WP4–WP5 to `abi.s0..s4` + `frame locals(...)` eliminates any risk of clobbering pinned `state` (`r15`) on x86-64.

---

## WP1 Results (Host Spine + `src/sys.asm` + `lookup_abi/gpu_tag`)

**Baseline (commit `61879e3`, pre-WP1):**
- `./sapphire` (`--target aapcs64`): **437,376 bytes**
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4196 s** (`[0.4196, 0.4246, 0.4171, 0.4239, 0.4183]`)

**Post-WP1:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **438,136 bytes** (**+760 B / +0.17%**; 86.2 KiB headroom under the 512 KiB ceiling)
- 5-run median self-compile wall time: **0.4349 s** (`[0.4349, 0.4468, 0.4359, 0.4332, 0.4285]`, **+0.0153 s / +3.6%**)
- Host spine (`src/spine.asm`, included by `src/sapphire.asm` and `tests/spine/sapphire.asm`): `pin state @ sysv_x64:r15, aapcs64:x28`, arch gate (`aarch64` + `x86` `bits 64`), ELF `e_machine`, `_start` (argc/argv, `mmap` arena with `r10` for arg3 on x86-64, `and rsp, -16`, `state` init). Verified end-to-end by `make test-spine` (`sysv_x64` **NATIVE** 5,016 B + `aapcs64` **EMULATED** 5,296 B, both matching C17 seed byte-for-byte).
- Contracts: **45/45** converted routines (`43` in `src/sys.asm` + `lookup_abi_tag`, `lookup_gpu_tag` in `src/sapphire.asm`) pass `sapphire check --target <profile> --contracts` with **PROVEN, 0 violated, 0 unproven, 0 findings** on both `aapcs64` and `sysv_x64`.
- Differential execution: all 43 returning converted routines have `.spec` files in `tests/difftest/specs/` run in both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs original native AArch64 in `tests/difftest/ref/`) modes; the 2 `noreturn` routines (`exit`, `out_overflow_fatal`) are verified end-to-end on both targets in `tests/spine/run.sh`.

### Per-Routine AArch64 Byte Deltas (45 Routines: +696 B total)

| Routine | Class | Base (B) | WP1 (B) | Delta (B) |
|---|---|---:|---:|---:|
| `sys.exit` | (e) | 8 | 8 | 0 |
| `sys.alloc` | (b) | 96 | 100 | +4 |
| `sys.write_fd` | (e) | 100 | 80 | -20 |
| `sys.strlen` | (a) | 36 | 36 | 0 |
| `sys.write_cstr` | (a) | 52 | 52 | 0 |
| `sys.write_dec` | (d) | 112 | 120 | +8 |
| `sys.dep_record` | (b) | 180 | 188 | +8 |
| `sys.read_file` | (e) | 224 | 304 | +80 |
| `sys.write_file` | (e) | 112 | 104 | -8 |
| `sys.out_overflow_fatal` | (e) | 68 | 68 | 0 |
| `sys.out_push_byte` | (b) | 32 | 40 | +8 |
| `sys.out_push_u16` | (b) | 32 | 44 | +12 |
| `sys.out_push_u32` | (b) | 32 | 44 | +12 |
| `sys.out_push_u64` | (b) | 32 | 44 | +12 |
| `sys.out_bytes` | (b) | 76 | 104 | +28 |
| `sys.out_fill` | (b) | 84 | 128 | +44 |
| `sys.out_cstr` | (a) | 40 | 32 | -8 |
| `sys.out_hex` | (a) | 48 | 40 | -8 |
| `sys.out_hex_raw` | (c) | 72 | 76 | +4 |
| `sys.out_hex_pad` | (d) | 72 | 68 | -4 |
| `sys.out_dec` | (d) | 96 | 116 | +20 |
| `sys.out_shex` | (b) | 52 | 44 | -8 |
| `sys.streq` | (b) | 56 | 56 | 0 |
| `sys.tolower_char` | (a) | 24 | 24 | 0 |
| `sys.strcaseeq` | (a) | 88 | 84 | -4 |
| `sys.strndup` | (b) | 88 | 112 | +24 |
| `sys.strdup_lower` | (a) | 100 | 104 | +4 |
| `sys.is_ident_start` | (a) | 56 | 72 | +16 |
| `sys.is_ident_char` | (a) | 28 | 28 | 0 |
| `sys.is_valid_ident` | (a) | 80 | 56 | -24 |
| `sys.parse_u64` | (b) | 184 | 264 | +80 |
| `sys.path_dirname` | (b) | 116 | 124 | +8 |
| `sys.path_join` | (b) | 208 | 248 | +40 |
| `sys.path_module_name` | (b) | 132 | 164 | +32 |
| `sys.path_normalize` | (c) | 356 | 484 | +128 |
| `sys.diag_err` | (b) | 164 | 156 | -8 |
| `sys.i128_fits_signed` | (d) | 108 | 184 | +76 |
| `sys.i128_fits_unsigned` | (d) | 52 | 68 | +16 |
| `sys.i128_fits_data_width` | (d) | 104 | 164 | +60 |
| `sys.str_join_dot` | (b) | 152 | 176 | +24 |
| `sys.str_has_char` | (b) | 32 | 36 | +4 |
| `sys.i128_cmp` | (b) | 48 | 72 | +24 |
| `sys.parse_i64` | (b) | 80 | 84 | +4 |
| `sapphire.lookup_abi_tag` | (b) | 68 | 72 | +4 |
| `sapphire.lookup_gpu_tag` | (b) | 68 | 72 | +4 |
| **Total (45 routines)** | | **4,048** | **4,744** | **+696** |

## WP4 Results (`std/gpu/shader_ir.asm` + `std/gpu/adreno/ir3.asm`)

- **Scope completed:** All 52 routines (`std/gpu/shader_ir.asm`: 24; `std/gpu/adreno/ir3.asm`: 28) converted to `do portable … end`; top-level `if_arch aarch64` gates lifted (constants/structs are unguarded across all arches; `contract` + `region text` guarded by `if_abi none / else` so zero-byte `import` works under `--target aarch64`/`--target x86` as well as `--target aapcs64`/`--target sysv_x64`); `x28`/`x24..x27` removed from `ir3_lower_shader_ir_prov` and `x24` removed from `ir3_lower_ext_op` (both use only `abi.s0..s4` + `frame locals(...)`, reserving `abi.s5`/`r15` for `pin state`).
- **Native arms:** 1 across all 52 routines — `shir_init` uses a 1-instruction `if_arch aarch64` / `elseif_arch x86` arm (`mov @num_bufs:32, w6` vs `mov @num_bufs:32, dword [rsp + 8]`) to preserve its 7-argument C/AArch64 ABI beyond `abi.arg0..arg5`. All other 51 routines have 0 native arms.
- **Contracts:** **52/52 PROVEN**, 0 violated, 0 unproven, 0 findings under `sapphire check --target aapcs64 --contracts` and `--target sysv_x64 --contracts` (exact parity with `bootstrap/sapphire` on both ABIs; self-contained ops `MUL_U32`, `FMA`, `SELECT`, Cat4 SFU, `FFRACT`, `LOAD/STORE_SHARED_U32`, `BARRIER`, and `SAMPLE_TEX2D` were delegated to `ir3_lower_ext_op` to keep `ir3_lower_shader_ir_prov` under the C17 seed's 8192-step contract-analysis budget).
- **Cross-host GPU output identity (`tests/difftest/test_wp4_gpu_ir3.sh`):** 12,696-byte canonical dump of `ShaderIrOp` streams, lowered Adreno A7xx `ir3` machine code, `ShaderArtifact` metadata, and `ShaderProvRec`/`ShaderRegRec` provenance across 6 shader workloads + error cases is **byte-identical** across native `sysv_x64`, emulated `aapcs64`, and the original AArch64 routines from git `main`.
- **AArch64 image delta (`wc -c sapphire`):** `437,376 B` → `439,176 B` (**`+1,800 B`**, `+0.41%`; matches `ir3.text` delta exactly since `shir.text` is not emitted into `./sapphire`; 85,112 B headroom below the 512 KiB ceiling).
- **Module totals:** `shir.text` `1,180 B` → `1,508 B` (`+328 B` A64; `1,452 B` x64; 6 pure tail-call leaves at `0 B` delta); `ir3.text` `8,500 B` → `10,300 B` (`+1,800 B` A64; `10,645 B` x64; 4 constant-encoder leaves at `0 B` delta).
- **Self-compile time (5-run median, `./sapphire build --target aapcs64 src/sapphire.asm`):** `0.4195 s` → `0.4239 s` (`+4.4 ms`, `+1.0%`, within run-to-run noise).
- **Test note:** Updated stale contract counts in `tests/test_gpu.sh` (`48` → `52` for `shader_ir + ir3` and `136` → `140` for `adreno_compute_ppm.asm`, reflecting 4 provenance/reg contracts added prior to WP4) and switched `shir.text`/`ir3.text` emitters in `tests/test_gpu.sh` and `Makefile` (`sapphire_fuzz`) from `--target aarch64` to `--target aapcs64`.

---

## WP2 Results (`src/ieee.asm` + `src/lexer.asm`)

**Baseline (commit `08743ce`, post-WP1):**
- `./sapphire` (`--target aapcs64`): **438,136 bytes**
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4351 s** (`[0.4389, 0.4373, 0.4351, 0.4338, 0.4270]`)
- Lexer throughput benchmark (10× `lexer.lex_source` on `src/a64_simd.asm`, 246,035 B × 10 = 2.35 MiB, `aapcs64` emulated): **0.0703 s** (`[0.0699, 0.0678, 0.0705, 0.0703, 0.0715]`, **33.4 MiB/s**)

**Post-WP2:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **439,088 bytes** (**+952 B / +0.22%**; 85.2 KiB headroom under the 512 KiB ceiling)
- 5-run median self-compile wall time: **0.4378 s** (`[0.4356, 0.4359, 0.4378, 0.4386, 0.4412]`, **+0.0027 s / +0.6%**)
- Lexer throughput benchmark (same 2.35 MiB input):
  - `aapcs64` portable (emulated): **0.0663 s** (`[0.0662, 0.0687, 0.0663, 0.0663, 0.0682]`, **35.4 MiB/s**, **-5.7% faster** than native AArch64 reference by eliminating per-token `bl .push_tok` and per-character `str/ldr [sp]` spills around `sys.is_ident_char`)
  - `sysv_x64` portable (native): **0.0088 s** (`[0.0087, 0.0088, 0.0089, 0.0090, 0.0085]`, **266.6 MiB/s**)
- Contracts: **18/18** converted routines (`14` in `src/ieee.asm` + `4` in `src/lexer.asm`) pass `sapphire check --target <profile> --contracts` with **PROVEN, 0 violated, 0 unproven, 0 findings** on both `aapcs64` and `sysv_x64` (`src/sapphire.asm` total: 130/130 PROVEN, 0 findings).
- Differential execution: all 18 routines have `.spec` files in `tests/difftest/specs/` (138 total vectors) passing both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved original AArch64 in `tests/difftest/ref/ieee_a64.asm` and `tests/difftest/ref/lexer_a64.asm`) modes.
- Native arms (7 routines, 10 sites total): `bi_bitlen` (`clz`/`bsr`), `bi_shl` (2× variable shift), `bi_mul_add` (64×64→128 `mul`+`umulh` + carry chain), `u64_to_fp_bits` (`clz` + variable left shift), `out_fp_imm8` (variable right shift + 2× `udiv`/`div`), `hex_val` (`if_abi sysv_x64` `mov @res:32, @chr:32` avoiding redundant move on AArch64), `lex_source` (128-bit `u128*10+digit` `umulh`+carry chain, plus 2× `if_abi sysv_x64` `mov @a0, @r0` before `ieee.parse_float_bits`). `bi_sub` and `pack_ratio` needed **zero** native arms (borrow via unsigned `<u`, precision `P ∈ {24, 53}` via constant shifts).

### Per-Routine AArch64 Byte Deltas (18 Routines: +956 B total)

| Routine | Class | Native Arms | Base (B) | WP2 (B) | Delta (B) | Vectors |
|---|---|---|---:|---:|---:|---:|
| `lexer.tok_ptr` | (b) | none | 12 | 20 | +8 | 4 |
| `lexer.hex_val` | (b) | 1 (`if_abi sysv_x64` ret move) | 64 | 80 | +16 | 12 |
| `lexer.parse_escape` | (c) | none | 476 | 516 | +40 | 12 |
| `lexer.lex_source` | (d) | 1 (`u128*10+d` `umulh`+carry) + 2 (`if_abi` `a0=r0`) | 4,220 | 4,504 | +284 | 13 |
| `ieee.bi_zero` | (a) | none | 24 | 28 | +4 | 3 |
| `ieee.bi_is_zero` | (a) | none | 40 | 40 | 0 | 4 |
| `ieee.bi_bitlen` | (d) | 1 (`clz`/`bsr`) | 56 | 64 | +8 | 6 |
| `ieee.bi_cmp` | (b) | none | 64 | 68 | +4 | 6 |
| `ieee.bi_sub` | (b) | none (portable `<u` borrow) | 56 | 76 | +20 | 5 |
| `ieee.bi_shl1` | (a) | none | 48 | 52 | +4 | 4 |
| `ieee.bi_shl` | (d) | 2 (variable shifts) | 144 | 172 | +28 | 6 |
| `ieee.bi_mul_add` | (d) | 1 (`mul`/`umulh` + carry) | 48 | 48 | 0 | 5 |
| `ieee.bi_mul_pow10` | (b) | none | 100 | 92 | -8 | 5 |
| `ieee.pack_ratio` | (c) | none (`P ∈ {24,53}` const shifts) | 540 | 648 | +108 | 10 |
| `ieee.parse_float_bits` | (c) | none | 984 | 1,200 | +216 | 18 |
| `ieee.u64_to_fp_bits` | (d) | 1 (`clz` + variable shift) | 216 | 312 | +96 | 11 |
| `ieee.encode_fp_imm8` | (b) | none | 96 | 164 | +68 | 9 |
| `ieee.out_fp_imm8` | (d) | 2 (var shift + `udiv`/`div`) | 228 | 288 | +60 | 5 |
| **Total (18 routines)** | | **10 sites** | **7,416** | **8,372** | **+956** | **138** |

---

## WP7 Results (`src/elf64_obj.asm` + `src/core_gc.asm`)

**Baseline (commit `08743ce`, pre-WP7):**
- `./sapphire` (`--target aapcs64`): **438,136 bytes**
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4368 s** (`[0.4385, 0.4437, 0.4368, 0.4349, 0.4340]`)

**Post-WP7:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **439,872 bytes** (**+1,736 B / +0.40%**; 84.4 KiB headroom under the 512 KiB ceiling)
- 5-run median self-compile wall time: **0.4588 s** (`[0.4588, 0.4623, 0.4512, 0.4581, 0.4733]`, **+0.0220 s / +5.0%**)
- **Native arms:** **0** across all 27 routines (100% pure `do portable`).
- **Parameter records (`>6`-arg routines):**
  - `elf64_obj.push_sym(bb*, PushSymArgs*)` — 48 B caller-owned struct (`PSA_NAME..PSA_SIZE`); all 8 callers internal to `write_object`.
  - `core_gc.open_chunk(ctx*, OpenChunkArgs*)` — 56 B caller-owned struct (`OCA_STMTS..OCA_HAS_LBL`); all 5 callers internal to `partition_stream`.
  - `debug_info.record_elf_layout(ElfLayoutArgs*)` — 56 B caller-owned struct (`ELA_SECS..ELA_TOTLEN`); sole caller is `elf64_obj.write_object` (updated in `src/debug_info.asm` with 0 B delta).
- **Implicit `x27` removal (`core_gc.asm`):** replaced module-global `x27` (`GcCtx*`) with an explicit `ctx` (`abi.arg0`) parameter across all 10 internal helpers; public `core_gc.run_gc()` signature unchanged.
- **Non-SP pair replacement (`core_gc.asm`, 24 sites):** replaced the 8× `ldp`/`stp` 64-byte struct copies in `remap_mcases`, `remap_asserts`, and `remap_marms` with explicit ascending single 64-bit `mem64` loads/stores (`off = 0..56 step 8`). Compaction strictly shifts elements toward lower indices (`dst < idx`), so `[dst, dst+64)` and `[src, src+64)` are disjoint and offset-0 fault ordering is preserved.
- **Contracts:** **27/27** converted routines (`11` in `src/elf64_obj.asm` + `16` in `src/core_gc.asm`) pass `sapphire check --target <profile> --contracts` with **PROVEN, 0 violated, 0 unproven, 0 findings** on both `aapcs64` and `sysv_x64`. Self-host `src/sapphire.asm` reaches **143/143 PROVEN** (+27 WP7 + 3 callee contracts in `src/core.asm` + 1 in `src/debug_info.asm`).
- **Differential execution:** all 27 routines have `.spec` files in `tests/difftest/specs/` (`elf64_obj_*.spec`, `core_gc_*.spec`) passing in both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs verbatim original AArch64 in `tests/difftest/ref/elf64_obj_a64.asm` and `tests/difftest/ref/core_gc_a64.asm`) modes.
- **ELF64 object byte-identity:** 25/25 `--emit obj` outputs (and 3 `--defogger` sidecars) across `test_obj.sh`, `test_abi.sh` (incl. `--prune` on `sysv_x64` + `aapcs64`), `kdb/test_provenance.sh`, `kdb/test_shaderprov.sh`, `addr_near_obj.asm`, and `tools/kdb/adapters/qemu/plugin.asm` are 100% byte-identical between pre-WP7 and post-WP7 `./sapphire`.

### Per-Routine AArch64 Byte Deltas (27 Routines: +1,736 B incl. data table)

| Routine | Class | Base (B) | WP7 (B) | Delta (B) |
|---|---|---:|---:|---:|
| `elf64_obj.bb_init` | (a) | 48 | 52 | +4 |
| `elf64_obj.bb_push_u8` | (a) | 24 | 24 | 0 |
| `elf64_obj.bb_push_u16` | (b) | 36 | 36 | 0 |
| `elf64_obj.bb_push_u32` | (b) | 52 | 40 | -12 |
| `elf64_obj.bb_push_u64` | (b) | 52 | 40 | -12 |
| `elf64_obj.strtab_add` | (b) | 60 | 72 | +12 |
| `elf64_obj.strtab_add_dot` | (b) | 60 | 72 | +12 |
| `elf64_obj.push_sym` | (c) | 116 | 100 | -16 |
| `elf64_obj.out_align` | (b) | 48 | 68 | +20 |
| `elf64_obj.meta_to_info` | (b) | 60 | 80 | +20 |
| `elf64_obj.write_object` | (c) | 2,396 | 2,772 | +376 |
| `core_gc.run_gc` | (c) | 864 | 1,032 | +168 |
| `core_gc.open_chunk` | (c) | 60 | 100 | +40 |
| `core_gc.close_chunk` | (b) | 24 | 32 | +8 |
| `core_gc.partition_stream` | (c) | 888 | 1,328 | +440 |
| `core_gc.chunk_falls_through` | (b) | 132 | 192 | +60 |
| `core_gc.is_uncond_terminator` | (b) | 100* | 100 | 0 |
| `core_gc.mark_chunk` | (b) | 72 | 84 | +12 |
| `core_gc.mark_sym` | (b) | 216 | 284 | +68 |
| `core_gc.walk_expr` | (c) | 492 | 680 | +188 |
| `core_gc.scan_stmt_refs` | (c) | 508 | 580 | +72 |
| `core_gc.seed_root_asserts` | (b) | 104 | 128 | +24 |
| `core_gc.scan_chunk_asserts` | (c) | 192 | 232 | +40 |
| `core_gc.compact_stream` | (c) | 564 | 632 | +68 |
| `core_gc.remap_mcases` | (b) | 112 | 148 | +36 |
| `core_gc.remap_asserts` | (b) | 124 | 168 | +44 |
| `core_gc.remap_marms` | (b) | 228 | 276 | +48 |
| **Total (27 routines, code)** | | **7,632** | **9,352** | **+1,720** |

*\*`is_uncond_terminator` baseline map range (284 B) included its 184 B trailing local terminator table, now emitted at module-level `gc_x86_terms`/`gc_a64_terms` (+16 B alignment/table delta, total image delta +1,736 B).*

## WP5 Results (`std/gpu/amd/rdna.asm`)

- **Scope completed:** All 16 routines in `std/gpu/amd/rdna.asm` converted to `do portable … end`; top-level `if_arch aarch64` gate lifted (constants and `struct RdnaOut` are unguarded across all arches; `contract` + `region text` guarded by `if_abi none / else` so zero-byte `import` works under `--target aarch64`/`--target x86` as well as `--target aapcs64`/`--target sysv_x64`); `x28`/`x24..x27` removed from `rdna_lower_shader_ir_prov` (uses only `abi.s0..s4` + `frame locals(...)`, leaving `abi.s5`/`r15`/`x28` free for `pin state`).
- **Native arms & `csel` rewrites:** **0 native arms** across all 16 routines. All **61 `csel` sites** (2 in `rdna_emit_buf_addr`, 59 in `rdna_lower_shader_ir_prov` selecting RDNA2 vs RDNA3 encodings or max-vreg/cf-depth tracking) were rewritten with explicit structured `if … else … end` control flow (sharing `.emit_wait_vm0` and `.emit_cb_execz` tails in `rdna_lower_shader_ir_prov`), contributing to the `+1,880 B` AArch64 delta (`+28 B` in `rdna_emit_buf_addr`, `+1,668 B` in `rdna_lower_shader_ir_prov` alongside 2-op ALU, shifted-op splits, and `frame locals(...)` spills).
- **Contracts:** **16/16 PROVEN**, 0 violated, 0 unproven, 0 findings under `sapphire check --target aapcs64 --contracts` and `--target sysv_x64 --contracts` (exact parity with `bootstrap/sapphire` on both ABIs; stays well within the C17 seed's 8192-step contract-analysis budget without adding extra helper contracts, keeping `src/sapphire.asm` at 112/112 PROVEN).
- **Cross-host GPU output identity (`tests/difftest/test_wp5_gpu_rdna.sh`):** 30,336-byte canonical dump of low-level encoders (`vop1`/`vop2`/`vop3`/`vcmp`/`inline_imm`/`patch_branch`/`reg_push`), RDNA2 (GFX10.3) and RDNA3 (GFX11) lowered machine code, `ShaderArtifact` metadata, and `ShaderProvRec`/`ShaderRegRec` provenance across 7 compute/vertex/fragment workloads + error cases is **byte-identical** across native `sysv_x64`, emulated `aapcs64`, and the preserved pre-WP5 native AArch64 reference (`tests/difftest/ref/std/gpu/amd/rdna.asm`).
- **AArch64 image delta (`wc -c sapphire`):** `439,936 B` → `441,816 B` (**`+1,880 B`**, `+0.43%`; matches `rdna.text` delta to the exact byte; 82,472 B headroom below the 512 KiB ceiling).
- **Module totals:** `rdna.text` `8,028 B` → `9,908 B` (`+1,880 B` A64; `9,570 B` x64; `rdna_emit_mov_imm`, `rdna_lower_shader_ir`, and `rdna3_lower_shader_ir` at `0 B` delta).
- **Self-compile time (5-run median, `./sapphire build --target aapcs64 src/sapphire.asm`):** `0.4343 s` → `0.4529 s` (`+18.6 ms`, `+4.3%`, emulated under `qemu-aarch64`).

## WP6 Results (`std/gpu/spirv.asm`)

- **Scope completed:** All 17 routines in `std/gpu/spirv.asm` converted to `do portable … end`; top-level `if_arch aarch64` gate lifted (constants/structs are unguarded across all arches; `contract` + `region text` guarded by `if_abi none / else` so zero-byte `import` works under `--target aarch64`/`--target x86` as well as `--target aapcs64`/`--target sysv_x64`); all 4 `s>5` routines (`spv_emit_cmp`, `spv_pass0`, `spv_emit_preamble`, `spirv_lower_shader_ir_prov`) reduced to `abi.s0..s4` + explicit `frame locals(...)` spills (reserving `abi.s5`/`r15` and `x28` for `pin state`), and all dynamic `stp [sp, -N]!` / `add sp, sp, N` pushes eliminated in favor of static frame slots.
- **Native arms:** **0** across all 17 routines. The 2 variable-shift sites in `spv_pass0` (`1 << idx` for `0..2` and `0..3`) were rewritten with portable bounded shifts, and the 4 bitmask loops in `spv_emit_preamble` were rewritten as right-shifting mask loops (`mask >>= 1`, test `mask & 1`).
- **Contracts:** **17/17 PROVEN**, 0 violated, 0 unproven, 0 findings under `sapphire check --target aapcs64 --contracts` and `--target sysv_x64 --contracts` (exact parity with `bootstrap/sapphire` on both ABIs; stays within the C17 seed's 8192-step contract-analysis budget without adding extra helper contracts, preserving `112/112` selfhost contracts).
- **Cross-host GPU output identity (`tests/difftest/test_wp6_gpu_spirv.sh`):** 38,120-byte canonical dump of lowered SPIR-V 1.0 words, `ShaderArtifact` metadata, and `ShaderProvRec`/`ShaderRegRec` provenance across 6 shader workloads (Compute XOR RGBA, Phase 3 f32/SFU/nested structured CF, Track 3 LDS/barrier/atomic, Track 5 Vertex + Fragment with `bary_f`/`sample_tex2d`/`ddx`/`ddy`, Extended f16/select/cmp/fimm/fmak/fnma/trig_turn) + 9 error/boundary rejections is **byte-identical** across native `sysv_x64`, emulated `aapcs64`, and the preserved pre-WP6 native AArch64 reference (`tests/difftest/ref/std/gpu/spirv.asm`). All 6 generated SPIR-V 1.0 modules also pass `spirv-val`.
- **AArch64 image delta (`wc -c sapphire`):** `439,936 B` → `441,480 B` (**`+1,544 B`**, `+0.35%`; matches `spirv.text` delta exactly; 82,808 B headroom below the 512 KiB ceiling).
- **Module totals:** `spirv.text` `17,172 B` → `18,716 B` (`+1,544 B` A64; `19,733 B` x64; 6 routines at `0 B` delta: `spv_load_vreg`, `spv_store_vreg`, `spv_bitcast`, `spv_emit_binop`, `spv_emit_glsl1`, `spv_emit_glsl2`).
- **Self-compile time (5-run median, `./sapphire build --target aapcs64 src/sapphire.asm`):** `0.4414 s` → `0.4539 s` (`+12.5 ms`, `+2.8%`, within run-to-run noise).
- **Test note:** Switched `gspv.text` runtime oracle emitter in `tests/test_gpu.sh` from `--target aarch64` to `--target aapcs64`, preserved pre-WP6 reference at `tests/difftest/ref/std/gpu/spirv.asm`, and added `tests/difftest/test_wp6_gpu_spirv.sh` to `tests/difftest/run.sh`.

## WP3 Results (`src/expr.asm`)

**Baseline (commit `658afff`, post-WP2):**
- `./sapphire` (`--target aapcs64`): **440,888 bytes**
- `module expr` (code + rodata): **3,544 bytes**
- Reference post-WP2 5-run median self-compile wall time: **0.4378 s** (in-session baseline under concurrent load: `0.6605 s`)

**Post-WP3:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **441,384 bytes** (**+496 B / +0.11%**; 82.9 KiB headroom under the 512 KiB ceiling)
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4334 s** (`[0.4383, 0.4713, 0.4300, 0.4326, 0.4334]`, **-1.0%** vs WP2 reference, within run-to-run noise)
- `module expr` size: **4,036 B** on `aapcs64` (**+492 B**), **4,177 B** on `sysv_x64`.
- **Interface decisions (0 caller edits across all 130 `expr.eval` call sites in 9 files):**
  - **`parse_bin` (7 args + 2 `blr` + 6 `adr` fn ptrs → 5 args, 0 `blr`, 0 `adr` fn ptrs):** `parse_bin` is module-private (called only by `parse_mul..parse_or`). Replaced `(sub_fn, op1, op2)` with precedence level `prec ∈ 0..5` in `abi.arg4`, loading `(op1, op2)` from a 12-byte `.ops_tbl` table and recursing directly (`invoke parse_unary` for `prec==0`, else `invoke parse_bin` with `prec-1`). Eliminates both `blr` sites and all 6 function-pointer `adr`s, shrinks `parse_mul..parse_or` from 16 B → 8 B each (`-48 B`), and makes `parse_bin` statically `PROVEN` under both `./sapphire check --contracts` and `./bootstrap/sapphire advise --contracts` (the C17 seed lacks `// advise:contract` callback annotations).
  - **`eval` (4-register return):** Mapped `(lo, hi, flags, ok)` to `(abi.ret0, abi.arg1, abi.arg2, abi.arg3)` — `x0..x3` on `aapcs64` and `rax, rsi, rdx, rcx` on `sysv_x64` (all 4 pairwise distinct via `assert_distinct`). Preserves exact AArch64 ABI compatibility with all 130 callers and `core.resolve_sym` (0 caller edits, 0 stack/memory traffic on recursive AST evaluation, saving ~1.5–2 KiB vs an out-struct across 130 call sites).
- **Native arms (1 routine, 9 sites total, all in `eval`):** 128-bit unary negate (`subs/sbc` vs `neg/adc/neg`), 128-bit add (`adds/adc` vs `add/adc`), 128-bit sub (×2, `subs/sbc` vs `sub/sbb`), 128-bit mul (`mul/umulh/madd` vs `mul/imul/add`), variable 128-bit `<<` (×2, `<64` and `>=64`), variable 128-bit arithmetic `>>` (×2, `<64` and `>=64`). All other 16 routines have **0 native arms**.
- **Contracts:** **16/16** self-contained routines in `src/expr.asm` are unconditionally contracted and **PROVEN** (`src/sapphire.asm` total: **146/146 PROVEN**, 0 violated, 0 unproven, 0 findings; `tests/test_selfhost.sh` updated `130` → `146`). All **17/17** routines (including `eval` against a contracted mock `core.resolve_sym`) pass `sapphire check --target <profile> --contracts` with **PROVEN, 0 violated, 0 unproven, 0 findings** on both `aapcs64` and `sysv_x64` (`eval` contract will be enabled directly in `src/expr.asm` in WP11 once `core.resolve_sym` is contracted).
- **Differential execution (`tests/difftest/specs/expr_*.spec`, 8 specs, 221 vectors):** All 221 vectors (100 deterministic generated i128 expression trees verified against a Python 128-bit oracle, 54 operator/precedence/associativity/i128 edge cases, 41 symbol/`$`/relocation-op/error-diagnostic cases, 14 `parse_reloc_op`, 8 direct `eval` AST, 3 `clear_ev_reloc`, and `make_node`/`make_int`/`make_priv_sym`/`make_unary`) pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved `tests/difftest/ref/expr_a64.asm`) modes.

### Per-Routine AArch64 Byte Deltas (17 Routines: +492 B total)

| Routine | Class | Native Arms | Base (B) | WP3 (B) | Delta (B) | Vectors |
|---|---|---|---:|---:|---:|---:|
| `expr.make_node` | (a) | none | 56 | 52 | -4 | 1 |
| `expr.make_int` | (a) | none | 52 | 52 | 0 | 1 |
| `expr.make_priv_sym` | (a) | none | 36 | 28 | -8 | 1 |
| `expr.make_unary` | (a) | none | 52 | 52 | 0 | 1 |
| `expr.parse` | (a) | none | 4 | 4 | 0 | 195 |
| `expr.parse_primary` | (c) | none | 852 | 956 | +104 | 195 |
| `expr.parse_reloc_op` | (b) | none | 276 | 268 | -8 | 14 |
| `expr.clear_ev_reloc` | (b) | none | 24 | 28 | +4 | 3 |
| `expr.parse_unary` | (c) | none | 196 | 220 | +24 | 195 |
| `expr.parse_bin` | (c) | none (`prec` 0..5, 0 `blr`) | 232 | 336 | +104 | 195 |
| `expr.parse_mul` | (b) | none | 16 | 8 | -8 | 195 |
| `expr.parse_add` | (b) | none | 16 | 8 | -8 | 195 |
| `expr.parse_shift` | (b) | none | 16 | 8 | -8 | 195 |
| `expr.parse_and` | (b) | none | 16 | 8 | -8 | 195 |
| `expr.parse_xor` | (b) | none | 16 | 8 | -8 | 195 |
| `expr.parse_or` | (b) | none | 16 | 8 | -8 | 195 |
| `expr.eval` | (d) | 9 (i128 neg/add/sub/mul/shl/shr) | 1,668 | 1,992 | +324 | 203 |
| **Total (17 routines)** | | **9 sites** | **3,544** | **4,036** | **+492** | **221** |

---

## WP8 Results (`src/debug_info.asm`)

**Baseline (commit `aa3f9d3`, pre-WP8):**
- `./sapphire` (`--target aapcs64`): **444,504 bytes**
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4734 s** (`[0.4734, 0.4696, 0.4814, 0.4683, 0.4790]`)

**Post-WP8:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **446,088 bytes** (**+1,584 B / +0.36%**; 78.2 KiB headroom under the 512 KiB ceiling; `debug_info` module `+1,556 B` + `src/shader.asm` caller `+28 B`)
- 5-run median self-compile wall time: **0.5138 s** (`[0.5101, 0.5157, 0.5308, 0.5111, 0.5138]`, **+0.0404 s / +8.5%**, emulated under `qemu-aarch64` — `src/debug_info.asm` is parsed on every self-compile even when `--defogger` is omitted)
- **Interface changes (2):**
  - `debug_info.record_shader_emit(ShaderEmitArgs*)` — 64 B caller-owned parameter record (`SEA_DATA_ITEM..SEA_EMIT_EXP`) replacing the 8-argument (`x0..x7`) signature; sole caller `src/shader.asm:3905` (`emit_as`) updated (`+28 B`).
  - `debug_info.build_gpu_tables(sbuf*, shbuf*, shrbuf*, shrgbuf*, out_counts*)` — 24 B caller-owned out-struct (`BGT_SH_CNT`, `BGT_SHR_CNT`, `BGT_SHRG_CNT`) replacing the 3-register return (`x0, x1, x2`); sole caller is `write_defogger_file` in `src/debug_info.asm`.
  - `debug_info.record_elf_layout(ElfLayoutArgs*)` kept its WP7 56 B parameter record unchanged.
  - Added internal 124 B portable leaf `fmt_priv_label(dst*, id)` (replaces `write_defogger_file`'s sole call to unported `frames.buf_u64`, avoiding any uncontracted external callee or edit to `src/frames.asm`).
- **Native arms (5 routines, 11 `if_arch` / 7 `if_abi` sites):**
  - `sha256_compress`: 6 `ror` native-arm blocks (10 32-bit rotations). Measured vs portable shift-or-shift on 1 MiB input (5-run median):
    - `ror` native arms: `584 B` A64 / `534 B` x64; `14.08 ms` A64 (emulated) / `3.16 ms` x64 (native, ~316 MiB/s).
    - Portable shift-or-shift: `792 B` A64 (+208 B) / `693 B` x64 (+159 B); `18.50 ms` A64 (+31.4%) / `4.39 ms` x64 (+38.9%).
    - Kept `ror` native arms (23–26% smaller and 24–28% faster on both targets).
  - `record_frame`: 2 variable left shifts (`1 << reg_num` via `lsl` / `shl cl`).
  - `record_elf_layout`: 1 unsigned division (`size / 24` via `udiv` / `xor edx, edx; div`).
  - `emit_range_row`: 1 unsigned division (`DB_LEN / 56` via `udiv` / `xor edx, edx; div`).
  - `fmt_priv_label`: 1 unsigned divmod (`val / 10, val % 10` via `udiv`+`msub` / `xor edx, edx; div`).
  - Plus 7 zero-cost `if_abi sysv_x64` `mov @a0/@res, @r0/@path_in` guards (in `map_path`, `emit_range_row`, `build_gpu_tables`, `write_defogger_file`) eliminating `[redundant-move]` on AArch64.
- **Contracts:** **33/33** routines in `src/debug_info.asm` pass `sapphire check --target <profile> --contracts` with **PROVEN, 0 violated, 0 unproven, 0 findings** on both `aapcs64` and `sysv_x64`. Self-host `src/sapphire.asm` reaches **193/193 PROVEN** (0 findings, byte-identical C17 seed vs self-hosted `advise`).
- **Differential execution:** all **33/33** routines have `.spec` files (`tests/difftest/specs/debug_info_*.spec`, 86 total vectors) passing both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP8 native AArch64 in `tests/difftest/ref/debug_info_a64.asm`) modes, plus `tests/difftest/test_wp8_sha256.sh` verifying `sha256_compute` against `sha256sum` on 29 vectors (5 NIST FIPS 180-4 vectors incl. `1,000,000 * 'a'` + 24 random inputs `1 B..64 KiB`) on both `sysv_x64` NATIVE and `aapcs64` EMULATED.
- **Sidecar byte-identity (pre-WP8 vs post-WP8 `./sapphire`):** **11/11** real-world suites (`src/sapphire.asm` `--map`/`--list`, `provenance/main.asm` `--prune`, `provenance/obj_mod.asm` `elf64-obj`, `--remap-path` space and `=` forms, `tools/kdb/main.asm` [9.54 MiB `.defogger`, 30.26 MiB `.list`], `examples/gpu/aquarium.asm` RDNA2 `--prune` [7.16 MiB `.defogger`, 36 shaders], `amd_hw_3d_cube.asm` RDNA2 & RDNA3, `adreno_hw_3d_cube.asm`, `adreno_hw_tex_pbr.asm`) are **100% byte-identical** across `.bin`, `.defogger`, `.map`, and `.list`.

### Per-Routine AArch64 Byte Deltas (33 Routines: +1,532 B code / +1,556 B module)

| Routine | Class | Native Arms | Base (B) | WP8 (B) | Delta (B) | Vectors |
|---|---|---|---:|---:|---:|---:|
| `debug_info.db_init` | (a) | none | 48 | 52 | +4 | 2 |
| `debug_info.db_ensure` | (b) | none | 124 | 120 | -4 | 3 |
| `debug_info.db_u8` | (a) | none | 56 | 60 | +4 | 2 |
| `debug_info.db_u16` | (b) | none | 68 | 72 | +4 | 2 |
| `debug_info.db_u32` | (b) | none | 84 | 76 | -8 | 2 |
| `debug_info.db_u64` | (b) | none | 84 | 76 | -8 | 2 |
| `debug_info.db_bytes` | (b) | none | 100 | 96 | -4 | 2 |
| `debug_info.db_align8` | (b) | none | 52 | 52 | 0 | 3 |
| `debug_info.sha256_compress` | (d) | 6 (`ror` × 10) | 504 | 584 | +80 | 1 |
| `debug_info.sha256_compute` | (c) | none | 356 | 408 | +52 | 6 (+29 oracle) |
| `debug_info.ensure_exp_init` | (b) | none | 48 | 56 | +8 | 2 |
| `debug_info.push_exp` | (b) | none | 148 | 148 | 0 | 3 |
| `debug_info.pop_exp` | (a) | none | 16 | 16 | 0 | 2 |
| `debug_info.pop_frame_exp` | (b) | none | 56 | 60 | +4 | 3 |
| `debug_info.clone_exp_under` | (c) | none | 220 | 252 | +32 | 3 |
| `debug_info.record_frame` | (d) | 2 (var `lsl`/`shl cl`) | 296 | 308 | +12 | 2 |
| `debug_info.push_rec_range` | (c) | none | 216 | 232 | +16 | 2 |
| `debug_info.push_rec_resv` | (b) | none | 132 | 136 | +4 | 2 |
| `debug_info.record_raw_stmt` | (b) | none | 104 | 104 | 0 | 3 |
| `debug_info.record_obj_stmt` | (b) | none | 216 | 232 | +16 | 4 |
| `debug_info.record_elf_layout` | (d) | 1 (`udiv`/`div` 24) | 220 | 220 | 0 | 2 |
| `debug_info.is_pmap_eq_opt` | (b) | none | 72 | 68* | -4 | 4 |
| `debug_info.add_path_prefix_map` | (b) | none | 168 | 212 | +44 | 4 |
| `debug_info.map_path` | (c) | 2 (`if_abi` ret move) | 392 | 556* | +164 | 6 |
| `debug_info.str_intern` | (b) | none | 160 | 188 | +28 | 4 |
| `debug_info.resolve_file_id` | (b) | none | 144 | 184 | +40 | 2 |
| `debug_info.find_line_cols` | (b) | none | 556 | 872 | +316 | 5 |
| `debug_info.emit_range_row` | (d) | 1 (`udiv`/`div` 56) + 1 `if_abi` | 672 | 660 | -12 | 2 |
| `debug_info.record_shader_emit` | (c) | none | 332 | 324 | -8 | 2 |
| `debug_info.build_gpu_tables` | (c) | 1 (`if_abi` `a0=r0`) | 1,536 | 1,852 | +316 | 1 |
| `debug_info.fmt_priv_label` | (d) | 1 (`udiv`/`div` 10) | — | 124 | +124 | 3 |
| `debug_info.write_defogger_file` | (c) | 3 (`if_abi` `a0=r0`) | 5,144 | 5,452 | +308 | 1 |
| `debug_info.emit_dir_entry` | (c) | none | 144 | 148 | +4 | 2 |
| **Total (33 routines, code)** | | **11 `if_arch` + 7 `if_abi`** | **12,468** | **14,000** | **+1,532** | **86 (+29)** |

*\*Excludes trailing module-level string literals `_ipm_pfx` (20 B) and `_mp_dot` (4 B); total module delta including data tables (`sha256_k`, `sha256_iv`, `_ipm_pfx`, `_mp_dot`) is `12,756 B` → `14,312 B` (`+1,556 B`).*

## WP9 Results (`src/core_abi.asm` + `src/core_decl.asm`)

**Baseline (commit `0036799`, pre-WP9):**
- `./sapphire` (`--target aapcs64`): **447,352 bytes** (`module core_abi`: 10,145 B; `module core_decl`: 11,959 B)
- Fixed-input 5-run interleaved median self-compile wall time (pre-WP9 `./sapphire` assembling pre-WP9 `src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4392 s** (`[0.4251, 0.4392, 0.4406, 0.4234, 0.4515]`)

**Post-WP9:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **449,984 bytes** (**+2,632 B / +0.59%**; 74.3 KiB headroom under the 512 KiB ceiling)
  - `module core_abi` (17 routines): `10,145 B` → `11,129 B` (**+984 B**)
  - `module core_decl` (27 routines): `11,959 B` → `13,451 B` (**+1,492 B**)
  - Caller parameter-record edits (`src/core.asm` ×6, `src/shader.asm` ×1) + alignment: **+156 B**
- Fixed-input 5-run interleaved median self-compile wall time (post-WP9 `./sapphire` assembling the **same** pre-WP9 `src/sapphire.asm`; output **byte-identical** to pre-WP9 binary): **0.4228 s** (`[0.4226, 0.4263, 0.4228, 0.4221, 0.4275]`, **−16.4 ms / −3.73%**)
- **Interface decisions:**
  - **8 `>6`-arg routines → caller-owned parameter records (`frame locals(...)`, pointer in `abi.arg0`):**
    - `core_abi.parse_contract_reg_list` (`CRLA_*`, 64 B; 3 callers all internal to `parse_contract_decl`, 0 external edits)
    - `core_abi.parse_contract_decl` (`CDA_*`, 56 B; 1 caller in `src/core.asm`)
    - `core_abi.parse_dll_import` (`DIA_*`, 64 B; 1 caller in `src/core.asm`)
    - `core_decl.add_const_int` (`ACIA_*`, 56 B; dropped unused `bits` arg; 5 internal callers + 1 in `src/shader.asm`)
    - `core_decl.parse_struct_decl` & `core_decl.parse_enum_decl` (`DBA_*`, 64 B; 1 caller each in `src/core.asm`)
    - `core_decl.record_assert` (`RAA_*`, 64 B; 1 internal caller + 1 in `src/core.asm`)
    - `core_decl.bind_region_params` (`BRPA_*`, 56 B; 1 caller in `src/core.asm`)
  - **5 `>2`-register returns → pairwise-distinct portable roles with `assert_distinct` (0 external caller edits, 0 stack/memory traffic):**
    - `core_abi.parse_contract_reg_num`: `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` / `rax, rsi, rdx`)
    - `core_abi.abi_resolve_role`: `(abi.ret0, abi.arg1, abi.arg2, abi.arg3)` (`x0..x3` / `rax, rsi, rdx, rcx`)
    - `core_decl.find_cli_define`: `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` / `rax, rsi, rdx`)
    - `core_decl.parse_reserve_type`: `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` / `rax, rsi, rdx`)
    - `core_decl.parse_region_attrs`: `(abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5)` (`x0..x5` / `rax, rsi, rdx, rcx, r8, r9`)
- **Native arms (4 routines with ISA-specific ops + `if_abi sysv_x64` zero-cost ret-to-arg moves):**
  - Variable bit shifts (`1 << reg_num` using `cl` on x86-64 / `lsl` on AArch64): `parse_contract_reg_list` (4 sites), `parse_pin_decl` (1 site), `eval_abi_cond` (1 site).
  - 7th arg pass to WP10's not-yet-migrated `core_emit.record_match_case`: `emit_region_into_current` (1 site: `mov x6, @t0` vs `mov qword [rsp], @t0` with `outargs 8`).
  - `parse_enum_decl`'s 128-bit increment needed **0 native arms** (`lo += 1; if lo == 0 then hi += 1 end`).
- **Contracts:**
  - **29/29** self-contained routines (`12` in `src/core_abi.asm` + `17` in `src/core_decl.asm`) contracted directly in `src/`, bringing `src/sapphire.asm` from **177 → 206/206 PROVEN** (0 violated, 0 unproven, 0 findings; `tests/test_selfhost.sh` updated to 206).
  - **44/44** routines (`17` `core_abi` + `27` `core_decl`) verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `--target aapcs64` and `--target sysv_x64` (selfhost `check` + C17 seed) via `tests/difftest/test_wp9_contracts.sh` (integrated into `tests/difftest/run.sh`).
- **Differential execution (`tests/difftest/specs/wp9_*.spec`, 40 specs covering all 44 routines, 251 vectors):** All 251 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP9 native AArch64 in `tests/difftest/ref/core_abi_a64.asm` and `tests/difftest/ref/core_decl_a64.asm`) modes.

### Per-Routine AArch64 Byte Deltas (44 Routines: +2,476 B code/rodata)

| Routine | Class | Native Arms | Base (B) | WP9 (B) | Delta (B) | Vectors |
|---|---|---|---:|---:|---:|---:|
| `core_abi.parse_contract_reg_num` | (b) | none (`if_abi` ret move) | 216 | 284 | +68 | 10 |
| `core_abi.parse_contract_reg_list` | (d) | 4 (`1 << reg` var shift) | 848 | 936 | +88 | 5 |
| `core_abi.parse_contract_decl` | (c) | none | 1,071 | 1,219 | +148 | 4 |
| `core_abi.abi_lookup_const` | (b) | none | 544 | 616 | +72 | 19 |
| `core_abi.gpu_lookup_const` | (b) | none | 704 | 752 | +48 | 18 |
| `core_abi.abi_resolve_role` | (b) | none | 1,484 | 1,664 | +180 | 32 |
| `core_abi.parse_dll_import` | (c) | none | 1,460 | 1,568 | +108 | 3 |
| `core_abi.abi_canon_name` | (a) | none | 156 | 156 | 0 | 8 |
| `core_abi.abi_phys_reg_name` | (b) | none | 648 | 664 | +16 | 8 |
| `core_abi.pin_buf_app` | (b) | none (`if_abi` ret move) | 36 | 52 | +16 | 3 |
| `core_abi.pin_find` | (b) | none | 96 | 120 | +24 | 2 |
| `core_abi.pin_find_by_reg` | (b) | none | 100 | 144 | +44 | 3 |
| `core_abi.pin_active_reg` | (b) | none | 52 | 68 | +16 | 4 |
| `core_abi.err_pin_unmapped` | (c) | none | 180 | 180 | 0 | 2 |
| `core_abi.err_pin_reserved` | (c) | none | 284 | 284 | 0 | 2 |
| `core_abi.err_pin_alias_conflict` | (c) | none | 140 | 140 | 0 | 1 |
| `core_abi.parse_pin_decl` | (d) | 1 (`1 << rnum` var shift) | 2,060 | 2,216 | +156 | 6 |
| `core_decl.add_inc_dir` | (a) | none | 72 | 64 | -8 | 2 |
| `core_decl.add_cli_define` | (c) | none | 344 | 456 | +112 | 7 |
| `core_decl.find_cli_define` | (b) | none | 120 | 120 | 0 | 7 |
| `core_decl.make_tag_variant_path` | (c) | none | 440 | 516 | +76 | 6 |
| `core_decl.make_gpu_abi_combo_path` | (b) | none | 132 | 224 | +92 | 2 |
| `core_decl.probe_dir_variants` | (b) | none | 124 | 136 | +12 | 3 |
| `core_decl.resolve_inc_path` | (c) | none | 292 | 324 | +32 | 3 |
| `core_decl.is_cmp_op` | (a) | none | 64 | 104 | +40 | 8 |
| `core_decl.eval_cmp_i128` | (b) | none | 144 | 200 | +56 | 7 |
| `core_decl.eval_arch_cond` | (c) | none | 424 | 492 | +68 | 9 |
| `core_decl.eval_abi_cond` | (d) | 1 (`1 << abi` var shift) | 224 | 268 | +44 | 7 |
| `core_decl.eval_gpu_cond` | (b) | none | 212 | 248 | +36 | 6 |
| `core_decl.eval_const_cond` | (c) | none | 264 | 272 | +8 | 6 |
| `core_decl.is_end_closed_opener` | (b) | none | 288 | 368 | +80 | 13 |
| `core_decl.add_const_int` | (c) | none | 236 | 180 | -56 | 1 |
| `core_decl.lookup_prim_type` | (b) | none | 464 | 476 | +12 | 9 |
| `core_decl.parse_struct_decl` | (c) | none | 2,188 | 2,384 | +196 | 4 |
| `core_decl.parse_enum_decl` | (c) | none (portable i128 `+1`) | 756 | 852 | +96 | 3 |
| `core_decl.record_assert` | (c) | none | 436 | 408 | -28 | 4 |
| `core_decl.validate_asserts` | (c) | none | 312 | 364 | +52 | 4 |
| `core_decl.find_region` | (a) | none | 108 | 108 | 0 | 2 |
| `core_decl.find_or_create_region` | (b) | none | 100 | 104 | +4 | 2 |
| `core_decl.emit_region_into_current` | (d) | 1 (7th arg to WP10 callee) | 992 | 1,188 | +196 | 1 |
| `core_decl.parse_reserve_type` | (c) | none | 524 | 568 | +44 | 4 |
| `core_decl.bind_region_params` | (c) | none | 536 | 636 | +100 | 4 |
| `core_decl.parse_region_params` | (c) | none | 508 | 608 | +100 | 4 |
| `core_decl.parse_region_attrs` | (c) | none | 1,606 | 1,734 | +128 | 6 |
| **Total (44 routines)** | | **7 ISA sites** | **21,989** | **24,465** | **+2,476** | **251** |

---

## WP18a Results (`src/a64_dis.asm`)

**Baseline (commit `f07e0ee`, pre-WP18a):**
- `./sapphire` (`--target aapcs64`): **448,936 bytes**
- `module a64_dis` (code + tables): **15,504 bytes**
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4403 s** (`[0.4288, 0.4446, 0.4377, 0.4403, 0.4410]`)
- Disassembler throughput (emulated under `qemu-aarch64`, 5-run median):
  - `./sapphire` (448,936 B): **0.0804 s** (`[0.0796, 0.0810, 0.0804, 0.0801, 0.0809]`, **5.33 MiB/s**)
  - 2 MiB random 32-bit word stream: **0.3686 s** (`[0.3753, 0.3686, 0.3697, 0.3666, 0.3675]`, **5.43 MiB/s**)

**Post-WP18a:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **451,320 bytes** (**+2,384 B / +0.53%**; 72.97 KiB headroom under the 512 KiB ceiling; matches `module a64_dis` delta `15,504 B → 17,888 B` to the exact byte)
- 5-run median self-compile wall time: **0.4530 s** (`[0.4530, 0.4588, 0.4578, 0.4453, 0.4494]`, **+0.0127 s / +2.9%**, emulated under `qemu-aarch64`)
- Disassembler throughput (emulated under `qemu-aarch64`, 5-run median):
  - `./sapphire` (448,936 B): **0.0858 s** (`[0.0851, 0.0863, 0.0858, 0.0850, 0.0862]`, **4.99 MiB/s**, **+6.7%**)
  - 2 MiB random 32-bit word stream: **0.4176 s** (`[0.4176, 0.4180, 0.4128, 0.4282, 0.4157]`, **4.79 MiB/s**, **+13.3%**)
- **Interface & structural decisions (0 caller edits across `src/sapphire.asm`, `src/core_emit.asm`, `src/a64_simd.asm`):**
  - Preserved all 9 public routine signatures and all exported data tables (`t_sh_names`, `t_ext_names`, `t_s_lsl_sp`, etc.) unchanged.
  - Split monolithic 2,940-line `disasm_one` into 5 clean internal helpers (`out_unknown`, `disasm_sys_br`, `disasm_dp_imm`, `disasm_dp_reg`, `disasm_ldst`) called in exact original dispatch order by `disasm_one`. This keeps every routine well under the C17 seed's 8192-step contract-analysis budget, isolates the two uncontracted external callees (`a64_enc.decode_bitmask` in `disasm_dp_imm`; `a64_simd.disasm_fp_simd` in `disasm_one`) so `out_unknown`, `disasm_sys_br`, `disasm_dp_reg`, and `disasm_ldst` are unconditionally contracted in `src/a64_dis.asm` immediately, and eliminates dynamic `str/ldr [sp, -16]!` pushes in favor of static `frame locals(...)` spill slots (`abi.s0..s4` only, leaving `abi.s5`/`r15` free for `pin state`).
  - Converted `out_comma`, `out_cond`, and `out_prfop` to `tail_invoke` leaves (`-12 B`, `-12 B`, `-20 B` on AArch64).
  - Rewrote `is_movwide` without `bic`/large masks using exact 16-bit lane shift/zero checks; rewrote all 53 `csel`/`cset` sites with structured `if … else … end` control flow and the 3 bounded `0..3` variable shifts (move-wide `hw*16`, unsigned-offset `size`) with portable constant shifts.
- **Native arms (1 `if_arch` site + 6 zero-cost `if_abi sysv_x64` ret-move guards across 14 routines):**
  - `sign_ext`: 1 `if_arch` arm (`lsl`/`asr` on AArch64 vs `shl`/`sar cl` on x86-64; **0 B** AArch64 delta).
  - `disasm_sys_br` (5 sites) and `disasm_ldst` (1 site): `if_abi sysv_x64` `mov @a0, @r0` after `sign_ext` arithmetic to avoid `[redundant-move]` on AArch64.
- **Contracts:** **11/14** routines in `src/a64_dis.asm` are unconditionally contracted and **PROVEN** (`src/sapphire.asm` total: **220/220 PROVEN**, 0 violated, 0 unproven, 0 findings, exact C17 seed == selfhost parity; `tests/test_selfhost.sh` updated `209` → `220`). All **14/14** routines — including the 3 deferred contracts (`disasm_dp_imm`, `disasm_one`, `disasm_buffer`, awaiting WP18b/WP19 contracting `a64_enc.decode_bitmask` and `a64_simd.disasm_fp_simd`) — pass `sapphire check --target <profile> --contracts` with **PROVEN, 0 violated, 0 unproven, 0 findings** on both `sysv_x64` and `aapcs64` in `tests/difftest/test_wp18a_a64_dis.sh`.
- **Differential execution:** 9 `.spec` files (`tests/difftest/specs/a64_dis_*.spec`, **115 vectors**) pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP18a native AArch64 in `tests/difftest/ref/a64_dis_a64.asm`) modes, plus `tests/difftest/test_wp18a_a64_dis.sh` verifying byte-identical 165,264 B output across 4,096 random AArch64 words on `sysv_x64` NATIVE == `aapcs64` EMULATED == preserved reference.
- **Disassembly byte-identity & full ISA audits:**
  - `sapphire disasm --target aarch64` (old vs new `./sapphire`) is **100% byte-identical** in both default and `--format asm --org 0x400000` modes across `./sapphire` (451,320 B → 4.13 MB / 1.80 MB), pre-WP18a `./sapphire` (448,936 B → 4.11 MB / 1.79 MB), a 4 MiB + 3 B random 32-bit word stream (1,048,576 words + 3 tail bytes → 42.62 MB / 20.57 MB), `spine_a64.bin`, `make_node_a64.bin`, and `indexed_mem_a64.bin`.
  - `bash tests/test_isa_a64_base.sh --full`: **0 failures** (2,800 valid forms, 200,000 random decode sweep with 0 disasm text mismatches, 39,801 round-trips, 31,545 differential operand perturbations).
  - `bash tests/test_isa_a64_fpsimd.sh --full`: **0 failures** (4,575 FP/SIMD forms, 200,000 sweep, 63,481 differential acceptance cases).

### Per-Routine AArch64 Byte Deltas (9 Original → 14 Routines: +2,384 B total)

| Routine | Class | Native Arms | Base (B) | WP18a (B) | Delta (B) | Contract | Vectors |
|---|---|---|---:|---:|---:|---|---:|
| `a64_dis.out_reg` | (b) | none | 132 | 132 | 0 | PROVEN (`src/`) | 9 |
| `a64_dis.out_comma` | (b) | none | 24 | 12 | -12 | PROVEN (`src/`) | 1 |
| `a64_dis.sign_ext` | (d) | 1 (`lsl`/`asr` vs `shl`/`sar cl`) | 20 | 20 | 0 | PROVEN (`src/`) | 10 |
| `a64_dis.out_cond` | (b) | none | 208* | 196* | -12 | PROVEN (`src/`) | 7 |
| `a64_dis.out_unknown` | (b) | none | — | 36 | +36 | PROVEN (`src/`) | via `disasm_one` |
| `a64_dis.disasm_sys_br` | (c) | 5 `if_abi` ret moves | — | 2,816 | +2,816 | PROVEN (`src/`) | via `disasm_one` |
| `a64_dis.disasm_dp_imm` | (c) | none | — | 2,096 | +2,096 | deferred (stub PROVEN) | via `disasm_one` |
| `a64_dis.disasm_dp_reg` | (c) | none | — | 3,524 | +3,524 | PROVEN (`src/`) | via `disasm_one` |
| `a64_dis.disasm_ldst` | (c) | 1 `if_abi` ret move | — | 4,084 | +4,084 | PROVEN (`src/`) | via `disasm_one` |
| `a64_dis.disasm_one` | (c) | none | 10,400 | 108 | -10,292 (+2,264 net†) | deferred (stub PROVEN) | 60 (+4,096 stream) |
| `a64_dis.out_sysreg` | (b) | none | 496* | 552* | +56 | PROVEN (`src/`) | 9 |
| `a64_dis.is_movwide` | (b) | none | 140 | 220 | +80 | PROVEN (`src/`) | 11 |
| `a64_dis.out_prfop` | (b) | none | 48 | 28 | -20 | PROVEN (`src/`) | 4 |
| `a64_dis.disasm_buffer` | (c) | none | 304 | 332 | +28 | deferred (stub PROVEN) | 4 (+4,096 stream) |
| **Total (code + local tables)** | | **1 `if_arch` + 6 `if_abi`** | **11,772** | **14,156** | **+2,384** | **11/14 in `src/`, 14/14 both ABIs** | **115 (+4,096)** |

*\*`out_cond` includes its trailing `.cond_names` table and `out_sysreg` includes its trailing `.dbg_names` table. †Net delta for `disasm_one` + its 5 split helpers (`out_unknown`, `disasm_sys_br`, `disasm_dp_imm`, `disasm_dp_reg`, `disasm_ldst`) is `10,400 B → 12,664 B` (`+2,264 B`). Total module size including all trailing string/pointer tables is `15,504 B → 17,888 B` (`+2,384 B`).*

---

## WP15 Results (`src/x86_x87.asm` + `src/x86_dis.asm`)

**Baseline (commit `f07e0ee`, pre-WP15):**
- `./sapphire` (`--target aapcs64`): **448,936 bytes**
- Module sizes: `x86_x87` = **8,016 B** (1,536 B code), `x86_dis` = **22,848 B** (18,232 B code)
- 5-run median self-compile wall time (`./sapphire build --target aapcs64 src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4410 s** (`[0.4422, 0.4394, 0.4414, 0.4359, 0.4410]`)

**Post-WP15:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **456,288 bytes** (**+7,352 B / +1.64%**; 68.0 KiB headroom under the 512 KiB ceiling)
- Module sizes: `x86_x87` = **8,208 B** (**+192 B**), `x86_dis` = **30,008 B** (**+7,160 B**)
- 5-run median self-compile wall time: **0.4510 s** (`[0.4473, 0.4534, 0.4510, 0.4568, 0.4375]`, **+10.0 ms / +2.3%**, emulated under `qemu-aarch64`)
- **Interface decisions (0 external caller edits across all files):**
  - `x86_x87.emit_mem_x87(EmitMemX87Args*)`: replaced the 8-argument (`x0..x7`) internal helper with a 64-byte caller-owned parameter record (`EMX_INSN..EMX_EXT`), reducing its preserved registers from 6 (`x19..x24`) + dynamic push down to 1 (`abi.s0`) and shrinking it from `224 B → 192 B` (`-32 B`). Sole caller is `x86_x87.try_encode`.
  - `x86_dis.decode_modrm_str(Dec*, rm_sz, show_sz, trail_imm)`: actual return registers are `(ok, reg_idx, cstr_ptr)` in `(x0, x1, x2)` (not `x0, x1, x4` as estimated in the static census). Mapped to `(abi.ret0, abi.arg1, abi.arg2)` with `assert_distinct` — resolves to `(x0, x1, x2)` on `aapcs64` and `(rax, rsi, rdx)` on `sysv_x64`, preserving 100% ABI compatibility with all 30+ unported callers in `src/x86_simd.asm` (0 caller edits).
  - `x86_dis.disasm_one`: decomposed into 5 cohesive module-private sub-decoders (`disasm_evex`, `disasm_vex`, `disasm_0f`, `disasm_1byte_lo`, `disasm_1byte_hi`) + 3 extracted helpers (`fmt_pfx`, `dec_imm_n`, `emit_moffs_mem`), eliminating all 242 dynamic `str/stp [sp, -16]!` pushes in favor of static `frame locals(...)` and keeping every routine well under the 8192-step contract-analysis budget.
  - `dec_u16`/`dec_u32`/`dec_u64`: replaced byte-at-a-time shifts and `dec_u32` double-calls with bounds-checked unaligned little-endian `mem16`/`mem32`/`mem64` loads (`dec_u64` is now a 0-stack leaf; `-60 B` total across the three).
- **Native arms & `csel` decision:**
  - **0 `csel` native arms** across all 85 `csel`/`cset` sites (all rewritten as structured `if … end`; 2-way `dst = A; if cond then dst = B end` matches AArch64 `csel` byte-for-byte in code size).
  - **1 `if_arch` arm total** across both files: `x86_x87.emit_mem_x87` sets `x6 = 0` (`if_arch aarch64`) for unported 7-arg `x86_simd.apply_rm_op` (will be removed in WP17 when `apply_rm_op` moves to a parameter record).
  - `x86_dis.asm` has **0 `if_arch` arms** (the 1 SIB `lsl x11, x11, x10` for `scale ∈ {1,2,4,8}` was rewritten portably without a variable shift; all 21 `lsl`+`asr` pairs became 1-instruction `sext8`/`sext16`/`sext32`). 170 zero-cost `if_abi sysv_x64` `mov @a0/@a1, @r0/@r1` return-register moves avoid `[redundant-move]` on AArch64.
- **Contracts:**
  - **17/24** self-contained routines are unconditionally contracted and **PROVEN** directly in `src/` (`src/x86_x87.asm`: `out_st`, `disasm_x87`; `src/x86_dis.asm`: `gp_name`, `dec_u8`, `dec_u16`, `dec_u32`, `dec_u64`, `dec_osize`, `dec_asize`, `out_disp_s`, `decode_modrm_str`, `fmt_pfx`, `dec_imm_n`, `emit_moffs_mem`, `disasm_evex`, `disasm_1byte_lo`, `disasm_1byte_hi`). Self-host `src/sapphire.asm` reaches **226/226 PROVEN** (0 findings, C17 seed == selfhost byte-for-byte; `tests/test_selfhost.sh` updated `209 → 226`).
  - **7/24** deferred contracts (`x86_x87.emit_fixed_x87`, `emit_mem_x87`, `try_encode` calling uncontracted `x86_enc.es_init`/`x86_simd.*`; `x86_dis.disasm_vex`, `disasm_0f`, `disasm_one`, `disasm_buffer` calling uncontracted `x86_simd.disasm_simd_op`) are verified standalone against contracted mocks in `tests/difftest/test_wp15_contracts.sh`: **24/24 WP15 routines PROVEN** (0 violated, 0 unproven, 0 findings; seed == selfhost) on both `aapcs64` and `sysv_x64`.
- **Differential execution (`tests/difftest/specs/x86_x87_*.spec` + `x86_dis_*.spec`, 15 specs, 107 vectors):** All 107 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved `tests/difftest/ref/x86_x87_a64.asm` and `x86_dis_a64.asm`) modes.
- **Observable disassembler byte-identity (pre-WP15 vs post-WP15 `./sapphire`):**
  - 6 MiB random byte streams (2 MiB each for 16-, 32-, and 64-bit modes, both listing and `--format asm` modes = **107.3 MiB** of disassembled text): **100% byte-identical**.
  - Real x86 binaries (`boot.bin` 16-bit, `bitscan.bin` 64-bit, `bootstrap/sapphire` `.text` 543.3 KiB = **3.43 MiB** of disassembled text): **100% byte-identical**.
  - Full x86 ISA audits: `test_isa_x86_gp.sh --full` (4,077/4,077 valid, 148/148 invalid, 61,039 decode sweep probes, 73,688 diff-accept, 0 failures) and `test_isa_x86_simd.sh --full` (8,264/8,264 positive, 92/92 negative, 20,638 decode sweep probes, 180,104 diff-accept, 0 failures).
- **Disassembler throughput (5-run median, `aapcs64` emulated under `qemu-aarch64`):**
  - `bootstrap/sapphire .text` (543.3 KiB real x86-64 code): `0.0876 s` (`6.06 MiB/s`) → `0.0847 s` (`6.27 MiB/s`, **-3.3% faster**).
  - 2 MiB random streams: 16-bit `3.86 → 3.73 MiB/s` (+3.6% time), 32-bit `4.54 → 4.35 MiB/s` (+4.4% time), 64-bit `4.56 → 4.40 MiB/s` (+3.7% time).

### Per-Routine AArch64 Byte Deltas (15 Original Routines → 24 Modular Routines)

| Routine | Class | Native Arms | Base (B) | WP15 (B) | Delta (B) | Vectors | Contract |
|---|---|---|---:|---:|---:|---:|---|
| `x86_x87.emit_fixed_x87` | (a) | none | 48 | 12 | -36 | 3 | deferred (WP17) |
| `x86_x87.emit_mem_x87` | (c) | 1 `if_arch` (`x6=0` for `apply_rm_op`) | 224 | 192 | -32 | 4 | deferred (WP16/17) |
| `x86_x87.try_encode` | (c) | none | 784 | 984 | +200 | 14 | deferred (WP16/17) |
| `x86_x87.out_st` | (b) | none | 48 | 40 | -8 | 4 | PROVEN (`src/`) |
| `x86_x87.disasm_x87` | (c) | none | 432 | 496 | +64 | 10 | PROVEN (`src/`) |
| `x86_dis.gp_name` | (b) | none | 96 | 96 | 0 | 10 | PROVEN (`src/`) |
| `x86_dis.dec_u8` | (a) | none | 56 | 56 | 0 | 3 | PROVEN (`src/`) |
| `x86_dis.dec_u16` | (b) | none | 68 | 56 | -12 | 3 | PROVEN (`src/`) |
| `x86_dis.dec_u32` | (b) | none | 92 | 56 | -36 | 3 | PROVEN (`src/`) |
| `x86_dis.dec_u64` | (b) | none | 68 | 56 | -12 | 3 | PROVEN (`src/`) |
| `x86_dis.dec_osize` | (b) | none | 108 | 116 | +8 | 8 | PROVEN (`src/`) |
| `x86_dis.dec_asize` | (b) | none | 56 | 48 | -8 | 6 | PROVEN (`src/`) |
| `x86_dis.decode_modrm_str` (+`out_disp_s`) | (c) | 6 `if_abi` (`a0=r0`) | 1,248 | 1,448 | +200 | 13 | PROVEN (`src/`) |
| `x86_dis.disasm_one` (+5 sub-decoders +3 helpers) | (c) | 164 `if_abi` (`a0/a1=r0/r1`) | 16,236 | 23,240 | +7,004 | 19 | 6 PROVEN (`src/`), 3 deferred (WP17) |
| `x86_dis.disasm_buffer` | (c) | none | 204 | 224 | +20 | 4 | deferred (WP17) |
| **Total (code)** | | **1 `if_arch` + 170 `if_abi`** | **19,768** | **27,120** | **+7,352** | **107** | **17 `src/` + 7 mock = 24/24** |

## WP14 Results (`src/shader.asm`)

**Baseline (commit `7eb93e0`, pre-WP14):**
- `./sapphire` (`--target aapcs64`): **451,568 bytes** (`shdr.*` 15 routines: **13,524 B**)
- Fixed-input 5-run interleaved median self-compile wall time (pre-WP14 `./sapphire` assembling pre-WP14 `src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4500 s** (`[0.4500, 0.4535, 0.4639, 0.4463, 0.4480]`)
- Fixed-input 5-run interleaved median `aquarium` compile wall time (`examples/gpu/aquarium.asm --target sysv_x64 --gpu amd_rdna2 --prune`, emulated under `qemu-aarch64`): **1.2247 s** (`[1.2353, 1.2247, 1.1905, 1.2006, 1.2411]`)

**Post-WP14:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **453,048 bytes** (**+1,480 B / +0.33%**; 71.2 KiB headroom under the 512 KiB ceiling)
  - `src/shader.asm` (15 routines): `13,524 B` → `14,980 B` (**+1,456 B**)
  - Sole external caller edit (`src/core.asm:3952` `shdr.emit_as` parameter record): **+24 B**
- Fixed-input 5-run interleaved median self-compile wall time (post-WP14 `./sapphire` assembling the **same** pre-WP14 `src/sapphire.asm`; output **byte-identical** 451,568 B): **0.4512 s** (`[0.4514, 0.4512, 0.4581, 0.4484, 0.4507]`, **+1.2 ms / +0.27%**)
- Fixed-input 5-run interleaved median `aquarium` compile wall time (post-WP14 `./sapphire` assembling the **same** `examples/gpu/aquarium.asm`; output **byte-identical** 4,509,696 B): **1.2381 s** (`[1.2286, 1.2371, 1.2491, 1.2381, 1.2399]`, **+13.5 ms / +1.10%**)
- **Interface decisions (1 external caller edit total):**
  - **`shdr.emit_as(EmitAsArgs*)`** (12 args: 8 regs + 4 stack → 1 pointer in `abi.arg0`, 96 B `EAA_*` record): sole external caller `src/core.asm:3952` updated (`+24 B`). Kept WP8's `debug_info.ShaderEmitArgs` (`SEA_*`) and WP9's `core_decl.AddConstIntArgs` (`ACIA_*`) parameter records as static `frame locals(...)` slots (zero dynamic `sub sp`).
  - **`shdr.sh_eval_const(ShEvalConstArgs*) -> (lo @ abi.ret0, hi @ abi.arg1, ok @ abi.arg2)`** (8 args → 1 pointer in `abi.arg0`, 64 B `SECA_*` record; 3-reg return on pairwise-distinct roles via `assert_distinct`): all 11 callers internal to `parse_decl`. Also fixed a pre-existing bug in `parse_decl`'s `, shared=<expr>` header check that passed `64` instead of `file` to `sh_eval_const`.
  - **`shdr.sh_push_op(ShOpBuf*, op, dst, src0, src1, imm32)`** (7 args + magic negative/positive frame offsets `[x1,-8]/[x1,56]/[x1,128]/[x1,136]` → 6 args in `abi.arg0..arg5` with explicit 40 B `SOB_*` buffer struct): all 25 callers internal to `parse_decl`.
  - **`shdr.sh_push_alias(ShAliasBuf*, name, kind, index)`** (magic `[x0,96]` frame offset → explicit 24 B `SAB_*` buffer struct): all 4 callers internal to `parse_decl`.
  - **`shdr.lower_target(sd, target, meta, prov_sink) -> (bytes_ptr @ abi.ret0, bytes_len @ abi.arg1, gpu_tgt @ abi.arg2)`**: 3-reg return on pairwise-distinct roles via `assert_distinct`; sole caller internal to `emit_as`.
  - **`shdr.parse_decl`** (6 args): signature unchanged (0 caller edits in `src/core.asm`); eliminated all dynamic `stp/ldp [sp, -16]!` pushes in favor of static `frame locals(...)`, expanded `cf_stack` to `u8[32]` matching `SH_CF_MAX_DEPTH = 32`.
- **Native arms:** **0 `if_arch` native arms** across all 15 routines (both `csel` sites in `lower_target` rewritten with structured `if … else … end`; both non-SP `ldp`/`stp` in `sh_push_alias` replaced with 3 `mem64` loads/stores). 3 zero-cost `if_abi sysv_x64` return-to-arg moves (`sh_ptr`, `parse_decl` `.pd_rhs_int`, `emit_as` `find_decl -> sh_ptr`) avoid `[redundant-move]` on AArch64.
- **Contracts:**
  - **12/15** self-contained routines contracted directly in `src/shader.asm`, bringing `src/sapphire.asm` from **238 → 250/250 PROVEN** (0 violated, 0 unproven, 0 findings; byte-identical selfhost vs C17 seed `advise`; `tests/test_selfhost.sh` updated to 250).
  - **3/15** deferred in `src/shader.asm` (`sh_eval_const`, `parse_decl`, `emit_as`) due to uncontracted callees in `core` / `core_decl` (`core.eval_layout_int`, `core.is_reserved`, `core.mark_org_blocked`, `core.add_stmt`, `core_decl.add_const_int`).
  - **15/15** routines verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `--target aapcs64` and `--target sysv_x64` (selfhost `check` + C17 seed) via `tests/difftest/test_wp14_contracts.sh` (integrated into `tests/difftest/run.sh`).
- **Differential execution (`tests/difftest/specs/wp14_*.spec`, 15 specs covering all 15 routines, 86 vectors):** All 86 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP14 native AArch64 in `tests/difftest/ref/shader_a64.asm`) modes.
- **GPU shader output byte-identity (pre-WP14 vs post-WP14 `./sapphire`):** **26/26** repository GPU programs (all 10 Adreno examples, all 10 AMD RDNA2/3 examples, `aquarium` [4.51 MiB binary, 7.16 MiB `.defogger`, 44 exhibits], and all 5 `kdb` GPU fixtures) plus **30/30** cross-ABI × 5-target × 3-stage matrix cases (`{aapcs64, sysv_x64} × {shader_ir, adreno_a7xx, amd_rdna2, amd_rdna3, spirv10} × {compute, vertex, fragment}`) are **100% byte-identical** across `.bin`, `.defogger`, and `.map`; all 6 SPIR-V 1.0 matrix outputs pass `spirv-val`.

### Per-Routine AArch64 Byte Deltas (15 Routines: +1,456 B code)

| Routine | Class | Native Arms | Base (B) | WP14 (B) | Delta (B) | Vectors | Contract |
|---|---|---|---:|---:|---:|---:|---|
| `shdr.sh_ptr` | (a) | 0 (`1 if_abi` ret move) | 16 | 16 | 0 | 3 | `src/` PROVEN |
| `shdr.find_decl` | (a) | 0 | 108 | 108 | 0 | 5 | `src/` PROVEN |
| `shdr.parse_raw_vreg` | (b) | 0 | 160 | 212 | +52 | 13 | `src/` PROVEN |
| `shdr.is_sh_reserved` | (b) | 0 | 76 | 92 | +16 | 10 | `src/` PROVEN |
| `shdr.find_alias` | (b) | 0 | 128 | 116 | -12 | 6 | `src/` PROVEN |
| `shdr.resolve_vreg` | (a) | 0 | 76 | 68 | -8 | 4 | `src/` PROVEN |
| `shdr.at_eol` | (a) | 0 | 56 | 80 | +24 | 4 | `src/` PROVEN |
| `shdr.sh_skip_line` | (a) | 0 | 108 | 96 | -12 | 4 | `src/` PROVEN |
| `shdr.sh_expr_uses_binding` | (b) | 0 | 220 | 236 | +16 | 7 | `src/` PROVEN |
| `shdr.sh_eval_const` | (c) | 0 | 112 | 112 | 0 | 5 | deferred (standalone PROVEN) |
| `shdr.sh_push_op` | (c) | 0 | 216 | 260 | +44 | 3 | `src/` PROVEN |
| `shdr.sh_push_alias` | (c) | 0 | 164 | 208 | +44 | 3 | `src/` PROVEN |
| `shdr.parse_decl` | (c) | 0 (`1 if_abi` ret move) | 10,056 | 11,172 | +1,116 | 8 | deferred (standalone PROVEN) |
| `shdr.lower_target` | (c) | 0 | 908 | 996 | +88 | 6 | `src/` PROVEN |
| `shdr.emit_as` | (c) | 0 (`1 if_abi` ret move) | 1,120 | 1,208 | +88 | 5 | deferred (standalone PROVEN) |
| **Total (15 routines)** | | **0 `if_arch` (+3 `if_abi`)** | **13,524** | **14,980** | **+1,456** | **86** | **12 `src/` + 3 standalone = 15/15** |

## WP10 Results (`src/core_emit.asm`)

**Baseline (commit `7eb93e0`, pre-WP10):**
- `./sapphire` (`--target aapcs64`): **451,568 bytes** (`module core_emit`: 11,252 B)
- Fixed-input 5-run interleaved median self-compile wall time (pre-WP10 `./sapphire` assembling pre-WP10 `src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host):
  - Default self-compile: **0.4513 s** (`[0.4502, 0.4501, 0.4663, 0.4532, 0.4513]`)
  - With `--list` (17.8 MiB listing): **16.5510 s** (`[16.5510, 16.4535, 16.4330, 17.0159, 18.8952]`)

**Post-WP10:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **453,160 bytes** (**+1,592 B / +0.35%**; 71.1 KiB headroom under the 512 KiB ceiling)
  - `module core_emit` (16 routines): `11,252 B` → `12,820 B` (**+1,568 B**)
  - Caller edits (`src/core_decl.asm`: `-32 B` from removing 7th-arg `if_arch` arm + `outargs 8` in `emit_region_into_current`; `src/ext.asm`: `+56 B` across 2 `record_match_case` call sites): **+24 B**
- Fixed-input 5-run interleaved median self-compile wall time (post-WP10 `./sapphire` assembling the **same** pre-WP10 `src/sapphire.asm`; outputs **byte-identical**):
  - Default self-compile: **0.4567 s** (`[0.4567, 0.4549, 0.4616, 0.4581, 0.4561]`, **+5.4 ms / +1.19%**, within run-to-run noise)
  - With `--list` (17.8 MiB listing): **1.1378 s** (`[1.4370, 1.1378, 1.1003, 1.7246, 1.0901]`, **−15.41 s / −93.13% / 14.5× faster**, via caller-owned 24 B `{src_base, line_num, byte_ptr}` forward-scan cache in `write_list_file` + `out_src_line` eliminating O(lines²) rescans)
- **Interface decisions:**
  - **`record_match_case` (7 args `x0..x6` → 1 arg `RmcArgs*`):** Parameter record offsets `RMC_MID..RMC_FILE` (56 B) match `sapphire.MatchCase` prefix (`MC_MID..MC_FILE`) verbatim. Removed WP9's temporary `if_arch` 7th-arg arm and `outargs 8` in `core_decl.emit_region_into_current` (now passes `src` directly as `RmcArgs*`, shrinking `emit_region_into_current` by 32 B and removing the last temporary native arm from `src/core_decl.asm`), and updated the 2 native callers in `src/ext.asm` (lines 4854, 4953).
  - **Non-SP pairs (6 sites):** Replaced all 6 `ldp ..., [x28, sapphire.ST_OUT_BUF]` pairs (`write_map_file`, `write_depfile`, `write_expand_stdout` ×2, `write_list_file` ×2) with explicit `mem64[state + ST_OUT_BUF]` / `mem64[state + ST_OUT_LEN]` loads.
- **Native arms:** **0 ISA `if_arch` arms** across all 16 routines (100% pure `do portable`; uses zero-cost `if_abi sysv_x64` `mov @a0, @r0` guards where a callee's return value feeds the next call's `arg0`, avoiding `[redundant-move]` on AArch64).
- **Contracts:**
  - **10/10** self-contained routines contracted directly in `src/core_emit.asm` (`apply_exports`, `next_match_id`, `record_match_case`, `out_cpu_features`, `write_map_file`, `out_dep_escaped`, `write_depfile`, `out_origin`, `out_src_line`, `out_pad_to`), bringing `src/sapphire.asm` from **238 → 248/248 PROVEN** (0 violated, 0 unproven, 0 findings; byte-identical selfhost `check` vs C17 seed; `tests/test_selfhost.sh` updated to 248).
  - **16/16** routines (including the 6 routines deferred in `src/` due to uncontracted callees in WP11/WP13/WP15/WP16/WP18: `assemble_file`, `layout_and_emit_obj`, `validate_match_cases`, `we_emit_one_stmt`, `write_expand_stdout`, `write_list_file`) verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `--target aapcs64` and `--target sysv_x64` (selfhost `check` + C17 seed) via `tests/difftest/test_wp10_contracts.sh` (integrated into `tests/difftest/run.sh`).
- **Differential execution (`tests/difftest/specs/wp10_*.spec`, 16 specs covering all 16 routines, 47 vectors):** All 47 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP10 native AArch64 in `tests/difftest/ref/core_emit_a64.asm`, with a `ref_wrap` unpack adapter for `record_match_case`) modes.
- **Output byte-identity (pre-WP10 vs post-WP10 `./sapphire`):** **13/13** real-world targets (`src/sapphire.asm` pre-WP10 & post-WP10 [17.9 MB `.list`, 1.6 MB `expand`], `tools/kdb/main.asm` [30.3 MB `.list`, 9.5 MB `.defogger`], `examples/gpu/aquarium.asm` RDNA2 `--prune` [4.5 MB bin, 10.5 MB `.list`, 7.2 MB `.defogger`], `tests/kdb/fixtures/provenance/main.asm` `--prune`, `obj_mod.asm` `elf64-obj` with/without `--prune`, `addr_near_obj.asm` x64 & a64, `tools/kdb/adapters/qemu/plugin.asm`, `amd_hw_3d_cube.asm`, `adreno_hw_3d_cube.asm`, `adreno_hw_tex_pbr.asm`) are **100% byte-identical** across raw/ELF64-obj binaries, `--list`, `--map`, `expand`, `--defogger`, and `--deps`.

### Per-Routine AArch64 Byte Deltas (16 Routines: +1,568 B total)

| Routine | Class | Native Arms | Base (B) | WP10 (B) | Delta (B) | Vectors |
|---|---|---|---:|---:|---:|---:|
| `core_emit.assemble_file` | (c) | none | 1,996 | 2,304 | +308 | 2 |
| `core_emit.apply_exports` | (b) | none | 392 | 472 | +80 | 4 |
| `core_emit.layout_and_emit_obj` | (c) | none | 2,968 | 3,556 | +588 | 2 |
| `core_emit.next_match_id` | (a) | none | 16 | 16 | 0 | 3 |
| `core_emit.record_match_case` | (c) | none | 408 | 380 | -28 | 2 |
| `core_emit.validate_match_cases` | (c) | none | 464 | 564 | +100 | 4 |
| `core_emit.out_cpu_features` | (b) | none | 260 | 288 | +28 | 4 |
| `core_emit.write_map_file` | (c) | none | 1,784 | 1,928 | +144 | 2 |
| `core_emit.out_dep_escaped` | (b) | none | 108 | 136 | +28 | 4 |
| `core_emit.write_depfile` | (b) | none | 172 | 176 | +4 | 2 |
| `core_emit.out_origin` | (a) | none | 72 | 60 | -12 | 2 |
| `core_emit.out_src_line` | (c) | none | 240 | 340 | +100 | 4 |
| `core_emit.out_pad_to` | (a) | none | 40 | 48 | +8 | 3 |
| `core_emit.we_emit_one_stmt` | (c) | none | 316 | 344 | +28 | 4 |
| `core_emit.write_expand_stdout` | (c) | none | 364 | 440 | +76 | 2 |
| `core_emit.write_list_file` | (c) | none | 1,652 | 1,768 | +116 | 3 |
| **Total (16 routines)** | | **0 ISA sites** | **11,252** | **12,820** | **+1,568** | **47** |

## WP18b Results (`src/a64_enc.asm`)

**Baseline (commit `03f65ce`, post-WP18a / pre-WP18b):**
- `./sapphire` (`--target aapcs64`): **453,952 bytes**
- `module a64_enc` (code + tables): **34,119 bytes**
- Fixed-input 5-run interleaved median self-compile wall time (pre-WP18b `./sapphire` assembling pre-WP18b `src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.4601 s** (`[0.4520, 0.4583, 0.4661, 0.4604, 0.4601]`)

**Post-WP18b:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **461,376 bytes** (**+7,424 B / +1.64%**; 62.9 KiB headroom under the 512 KiB ceiling; matches `module a64_enc` delta `34,119 B → 41,543 B` to the exact byte, 0 B external caller delta)
- Fixed-input 5-run interleaved median self-compile wall time (post-WP18b `./sapphire` assembling the **same** pre-WP18b `src/sapphire.asm`; output **100% byte-identical** at `453,952 B`): **0.4732 s** (`[0.4724, 0.4722, 0.4769, 0.4751, 0.4732]`, **+0.0131 s / +2.86%**, emulated under `qemu-aarch64`)
- **Interface & structural decisions (0 external caller edits across `src/frames.asm`, `src/ext.asm`, `src/core_emit.asm`, `src/core_abi.asm`, `src/core.asm`, `src/advise.asm`, `src/advise_rules.asm`, `src/a64_dis.asm`, `src/a64_simd.asm`):**
  - Preserved all 27 public routine signatures and exported data tables (`a64_sys_tbl`, `a64_sysop_tbl`) unchanged.
  - Mapped 4-register return `encode_bitmask(val, reg_bits) -> (ok, N, immr, imms)` to pairwise-distinct `(abi.ret0, abi.arg1, abi.arg2, abi.arg3)` (`x0..x3` / `rax, rsi, rdx, rcx`) and 5-register return `parse_lse_mnem(mnem) -> (kind, opc, A, R, sz)` to pairwise-distinct `(abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4)` (`x0..x4` / `rax, rsi, rdx, rcx, r8`) with `assert_distinct` (0 caller edits, 0 out-struct memory traffic).
  - Split monolithic 4,588-line `encode_stmt` into 8 clean category helpers (`enc_sys_misc`, `enc_branch_adr`, `enc_mov`, `enc_addsub_logic`, `enc_shift_dp`, `enc_cond_sel`, `enc_ldst_pair_excl`, `enc_ldst_single`) with uniform `(status, word)` return convention, dispatched in exact original order by `encode_stmt`. Keeps every routine well under the C17 seed's 8192-step contract-analysis budget and eliminates all dynamic `str/stp [sp, -16]!` pushes in favor of static `frame locals(...)` spill slots (`abi.s0..s4` only, reserving `abi.s5`/`r15` for `pin state`).
  - Eliminated all `udiv`/`sdiv`/`subs`+`sbc`/`negs`+`sbc`/variable-shift sites outside the 3 bitmask routines (`rotr_n`, `encode_bitmask`, `decode_bitmask`): 128-bit `tgt - pc` uses portable `<u` borrow, `enc_add_sub` 128-bit negate when `hi == -1` uses `lo = -lo`, `(w - sh) % w` for `w ∈ {32, 64}` uses conditional wrap, `sdiv` by 4/8 uses `>>>= 2/3`, `sz ∈ {0..3}` scaling uses constant shifts, and `enc_mov_imm` shifts `mask <<= 16` / `tmp >>= 16` per lane.
  - Fixed latent bug in `parse_creg` (now passes explicit `max_val = 15` to `parse_u_dec` and checks `r0 < 0` before dereferencing `end_ptr`).
- **Native arms (3 routines with ISA-specific ops + zero-cost `if_abi sysv_x64` ret/arg moves):**
  - `rotr_n`: 4 `if_arch` arms (`udiv`/`msub` vs `div`, `ror` vs `ror cl`, `lsl` vs `shl cl`, `lsr`/`lsl` vs `shr`/`shl cl`).
  - `encode_bitmask`: 4 `if_arch` arms (`lsl` vs `shl cl` for element-mask and pattern replication; bit-counting rewritten as portable `>>= 1`).
  - `decode_bitmask`: 4 `if_arch` arms (`lsr`/`lsl` vs `shr`/`shl cl` for bitmask decode & replication).
  - All other 32 routines (including all 8 `encode_stmt` category helpers and `encode_stmt` itself) have **0 `if_arch` arms**; 14 zero-cost `if_abi sysv_x64` moves eliminate `[redundant-move]` on AArch64.
- **Contracts:**
  - **23/35** self-contained routines in `src/a64_enc.asm` contracted unconditionally in `src/`, plus enabled deferred `a64_dis.disasm_dp_imm` contract in `src/a64_dis.asm` (bringing `src/sapphire.asm` from **249 → 273/273 PROVEN**, 0 violated, 0 unproven, 0 findings, exact C17 seed == selfhost parity; `tests/test_selfhost.sh` updated to 273).
  - **35/35** routines in `src/a64_enc.asm` (23 in `src/` + 12 deferred calling `expr.eval`/`core.*`/`a64_simd.*`) verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `sysv_x64` and `aapcs64` in `tests/difftest/test_wp18b_a64_enc.sh`.
- **Differential execution:** 19 `.spec` files (`tests/difftest/specs/a64_enc_*.spec`, **135 vectors**) pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP18b native AArch64 in `tests/difftest/ref/a64_enc_a64.asm`) modes, plus `tests/difftest/test_wp18b_a64_enc.sh` verifying **189 AArch64 instructions (756 B)** lexed, parsed (`parse_insn`), and encoded (`encode_stmt`) byte-identically across `sysv_x64` NATIVE == `aapcs64` EMULATED == preserved reference.
- **Byte-identity sweep & full ISA audits:**
  - Pre-WP18b vs post-WP18b `./sapphire` sweep: **349/349** AArch64 `.asm` entry points across the repo (incl. `src/sapphire.asm`, `tools/sapphire_fuzz/main.asm`) are **100% byte-identical**, and **25/25** invalid AArch64 inputs produce byte-identical diagnostics.
  - `bash tests/test_isa_a64_base.sh --full`: **0 failures** (2,800 valid forms, 6,636/6,636 bitmask immediates, 128/128 non-encodable rejections, 133/133 invalid rejections, 200,000 random decode sweep, 39,801 round-trips, 31,545 differential operand perturbations).
  - `bash tests/test_isa_a64_fpsimd.sh --full`: **0 failures** (4,575 FP/SIMD forms, 200,000 sweep, 94/94 invalid rejections, 63,481 differential acceptance cases).

### Per-Routine AArch64 Byte Deltas (27 Original → 35 Routines: +7,424 B total)

| Routine | Class | Native Arms | Base (B) | WP18b (B) | Delta (B) | Contract | Vectors |
|---|---|---|---:|---:|---:|---|---:|
| `a64_enc.parse_reg` | (b) | none | 520 | 496 | -24 | PROVEN (`src/`) | 22 |
| `a64_enc.is_reg` | (a) | none | 24 | 40 | +16 | PROVEN (`src/`) | 5 |
| `a64_enc.parse_cond` | (b) | none | 436* | 436* | 0 | PROVEN (`src/`) | 9 |
| `a64_enc.parse_mod` | (b) | none | 360* | 360* | 0 | PROVEN (`src/`) | 9 |
| `a64_enc.parse_u_dec` | (b) | none | 88 | 108 | +20 | PROVEN (`src/`) | 7 |
| `a64_enc.match_prefix_ci` | (a) | 1 `if_abi` | 64 | 72 | +8 | PROVEN (`src/`) | 3 |
| `a64_enc.parse_sysreg` | (b) | 3 `if_abi` | 680* | 788* | +108 | PROVEN (`src/`) | 12 |
| `a64_enc.parse_barrier` | (b) | none | 336* | 344* | +8 | PROVEN (`src/`) | 5 |
| `a64_enc.parse_prfop` | (b) | none | 736* | 744* | +8 | PROVEN (`src/`) | 4 |
| `a64_enc.parse_creg` | (b) | none | 76 | 104 | +28 | PROVEN (`src/`) | 6 |
| `a64_enc.parse_lse_mnem` | (b) | none | 836* | 848* | +12 | PROVEN (`src/`) | via corpus |
| `a64_enc.rotr_n` | (d) | 4 (`udiv`/`ror`/var-shift) | 68 | 92 | +24 | PROVEN (`src/`) | 7 |
| `a64_enc.encode_bitmask` | (d) | 4 (var `lsl`/`shl cl`) | 388 | 484 | +96 | PROVEN (`src/`) | via `enc_mov_imm` |
| `a64_enc.decode_bitmask` | (d) | 4 (var `lsr`/`lsl`) | 220 | 284 | +64 | PROVEN (`src/`) | 6 |
| `a64_enc.is_cond_mnem` | (b) | none | 268* | 276* | +8 | PROVEN (`src/`) | 6 |
| `a64_enc.parse_mem` | (c) | none | 1,028* | 1,276* | +248 | PROVEN (`src/`) | via corpus |
| `a64_enc.parse_insn` | (c) | none | 1,924* | 2,220* | +296 | deferred (stub PROVEN) | 189 corpus |
| `a64_enc.op_ptr` | (a) | 1 `if_abi` | 20 | 20 | 0 | PROVEN (`src/`) | via corpus |
| `a64_enc.is_r64` | (a) | none | 28 | 40 | +12 | PROVEN (`src/`) | 5 |
| `a64_enc.is_zr_gp` | (a) | none | 28 | 40 | +12 | PROVEN (`src/`) | 5 |
| `a64_enc.is_sp_gp` | (a) | none | 28 | 40 | +12 | PROVEN (`src/`) | 5 |
| `a64_enc.mod_to_shift` | (a) | 1 `if_abi` | 32 | 40 | +8 | PROVEN (`src/`) | 6 |
| `a64_enc.mod_to_ext` | (a) | 1 `if_abi` | 32 | 40 | +8 | PROVEN (`src/`) | 5 |
| `a64_enc.enc_branch_rel` | (b) | none | 300* | 348* | +48 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_mov_imm` | (b) | none | 416* | 492* | +76 | PROVEN (`src/`) | 8 |
| `a64_enc.enc_add_sub` | (c) | none | 1,468* | 1,960* | +492 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_sys_misc` | (c) | 2 `if_abi` | — | 2,276 | +2,276 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_branch_adr` | (c) | none | — | 1,688 | +1,688 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_mov` | (c) | 2 `if_abi` | — | 1,616 | +1,616 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_addsub_logic` | (c) | 1 `if_abi` | — | 2,368 | +2,368 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_shift_dp` | (c) | none | — | 4,832 | +4,832 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_cond_sel` | (c) | none | — | 1,328 | +1,328 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_ldst_pair_excl` | (c) | 2 `if_abi` | — | 2,796 | +2,796 | deferred (stub PROVEN) | via corpus |
| `a64_enc.enc_ldst_single` | (c) | 1 `if_abi` | — | 3,600 | +3,600 | deferred (stub PROVEN) | via corpus |
| `a64_enc.encode_stmt` | (c) | none | 19,176† | 272 | -18,904 (+5,900 net†) | deferred (stub PROVEN) | 189 corpus |
| **Total (`module a64_enc`)** | | **12 `if_arch` + 15 `if_abi`** | **34,119** | **41,543** | **+7,424** | **23/35 in `src/`, 35/35 both ABIs** | **135 (+189)** |

*\*Includes local trailing string/lookup tables (`a64_sys_tbl` = 2,312 B, `a64_sysop_tbl` = 2,228 B, and `_k_*`/`_*_tbl` = 4,300 B, all unchanged). †Net delta for `encode_stmt` + its 8 split helpers (excluding unchanged 4,300 B trailing string/lookup tables) is `+5,900 B`.*

---

## WP19 Results (`src/a64_simd.asm`)

**Baseline (commit `debddfb`, pre-WP19):**
- `./sapphire` (`--target aapcs64`): **473,640 bytes**
- `module a64_simd` (code + tables): **42,604 bytes**
- Fixed-input 5-run interleaved median self-compile wall time (pre-WP19 `./sapphire` assembling `src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host): **0.5807 s** (`[0.5807, 0.5925, 0.5847, 0.5773, 0.5796]`)
- Disassembler throughput on 4 MiB random 32-bit word stream (5-run interleaved median, emulated under `qemu-aarch64`): **0.7778 s** (`[0.7778, 0.7741, 0.7743, 0.7794, 0.7780]`, **5.14 MiB/s**)

**Post-WP19:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **501,088 bytes** (**+27,448 B / +5.80%**; 23.2 KiB headroom under the 512 KiB ceiling; matches `module a64_simd` delta `42,604 B → 70,052 B` to the exact byte, 0 B external caller delta)
- Fixed-input 5-run interleaved median self-compile wall time (post-WP19 `./sapphire` assembling the **same** `src/sapphire.asm`; output **100% byte-identical**): **0.5799 s** (`[0.5855, 0.5779, 0.5799, 0.5789, 0.5838]`, **-0.0008 s / -0.14%**, within run-to-run noise)
- Disassembler throughput on 4 MiB random 32-bit word stream (5-run interleaved median, emulated under `qemu-aarch64`): **0.9416 s** (`[0.9418, 0.9402, 0.9433, 0.9392, 0.9416]`, **4.25 MiB/s**, **+21.1%**)
- **Interface & structural decisions (0 external caller edits across `src/a64_enc.asm` and `src/a64_dis.asm`):**
  - Preserved all 18 original routine signatures and all exported data tables (`t_arr_names`, `m_*`, `t_*`) unchanged.
  - Mapped all three 3-register return routines (`parse_vlist_suf`, `vec_arr_info`, `try_encode`) to pairwise-distinct `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` on `aapcs64`, `rax, rsi, rdx` on `sysv_x64`) with `assert_distinct` (0 caller edits).
  - Split monolithic 5,017-line `try_encode` into 9 cohesive category helpers (`enc_ldst_fp`, `enc_scalar_fp3`, `enc_scalar_fp2`, `enc_vec_3same`, `enc_vec_elem`, `enc_vec_shift_cmp`, `enc_vec_4op`, `enc_vec_2op`, `enc_vec_modimm`) with uniform `(status, word)` return in `(abi.ret0, abi.ret1)` dispatched in exact original order by `try_encode`, and split 4,062-line `disasm_fp_simd` into 7 category helpers (`disasm_ldst_fp`, `disasm_scalar_fp`, `disasm_crypto_scalar`, `disasm_vec_misc`, `disasm_vec_elem_red`, `disasm_vec_2reg`, `disasm_vec_3op`) returning `handled (1/0)`. Keeps every routine well under the C17 seed's 8192-step contract-analysis budget, eliminates all dynamic `str/stp [sp, -N]!` pushes in favor of static `frame locals(...)`, and uses only `abi.s0..s4` (leaving `abi.s5`/`r15` free for `pin state`).
  - Used `:=` (copy-if-distinct) everywhere for return-to-arg copies: **0 `if_abi` copy arms** anywhere in `src/a64_simd.asm`.
  - Rewrote all 122 `csel`/`cset` sites with structured `if … else … end` control flow, and replaced bounded `16 >> lsz` shifts in `parse_vreg_suffix` and `parse_vlist` with portable `if/elseif` chains (0 native arms in both).
- **Native arms (45 `if_arch` variable-shift sites across 10 helpers; 0 `if_abi` arms):**
  - All 45 `if_arch` arms are variable shifts (`lsl`/`lsr`/`asr` on AArch64 vs `push rcx; mov rcx, @t1; shl/shr/sar @t0, cl; pop rcx` on x86-64): `enc_ldst_fp` (6), `enc_scalar_fp3` (1), `enc_vec_3same` (2), `enc_vec_shift_cmp` (5), `enc_vec_2op` (12), `enc_vec_modimm` (1), `disasm_ldst_fp` (4), `disasm_crypto_scalar` (4), `disasm_vec_misc` (6), `disasm_vec_2reg` (2), `disasm_vec_3op` (2). All other 23 routines have **0 native arms**.
- **Contracts:**
  - **27/34** self-contained routines in `src/a64_simd.asm` contracted unconditionally in `src/` (all 10 parser/helper routines, 3 self-contained encoder helpers `enc_vec_3same`/`enc_vec_elem`/`enc_vec_2op`, all 6 `out_*` helpers, all 7 `disasm_*` helpers + `disasm_fp_simd`), PLUS enabled **3 deferred sibling contracts**: `a64_dis.disasm_one`, `a64_dis.disasm_buffer` (in `src/a64_dis.asm`) and `a64_enc.parse_insn` (in `src/a64_enc.asm`). Brings `src/sapphire.asm` from **312 → 342/342 PROVEN** (0 violated, 0 unproven, 0 findings, byte-identical C17 seed == selfhost parity; `tests/test_selfhost.sh` updated to 342).
  - **34/34** routines in `src/a64_simd.asm` (27 in `src/` + 7 deferred calling `expr.eval`/`core.*`: `enc_ldst_fp`, `enc_scalar_fp3`, `enc_scalar_fp2`, `enc_vec_shift_cmp`, `enc_vec_4op`, `enc_vec_modimm`, `try_encode`) verified **PROVEN (0 violated, 0 unproven, 0 findings, seed parity)** on both `sysv_x64` and `aapcs64` in `tests/difftest/test_wp19_a64_simd.sh`.
- **Differential execution:** 14 `.spec` files (`tests/difftest/specs/a64_simd_*.spec`, **94 vectors**) pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP19 native AArch64 in `tests/difftest/ref/a64_simd_a64.asm`) modes, plus `tests/difftest/test_wp19_a64_simd.sh` verifying **211 FP/SIMD instructions (844 B)** lexed, parsed (`a64_enc.parse_insn` → `parse_vreg_suffix`/`parse_vlist`/`parse_vlist_suf`), and encoded (`try_encode` across all 9 helpers) AND **4,096 random 32-bit words (14,430 B)** disassembled via `disasm_fp_simd` byte-identically across `sysv_x64` NATIVE == `aapcs64` EMULATED == preserved reference.
- **Byte-identity sweep & full ISA audits:**
  - Pre-WP19 vs post-WP19 `./sapphire` sweep: **252/252** AArch64 `.asm` entry points assemble 100% byte-identical, **469/469** error inputs match diagnostics byte-for-byte, **20/20** invalid FP/SIMD inputs produce byte-identical diagnostics.
  - Multi-MB disassembly byte-identity (old vs new `./sapphire`): 4 MiB random word stream (`42,626,995 B` default, `20,579,587 B` `--format asm --org 0x400000`) and `./sapphire` (`4,575,195 B`) are 100% byte-identical.
  - `bash tests/test_isa_a64_fpsimd.sh --full`: **0 failures** (4,575/4,575 encodings, 4,575/4,575 disasm & round-trips, 200,000 random decode sweep, 94/94 invalid rejections, 63,481 differential acceptance cases).
  - `bash tests/test_isa_a64_base.sh --full`: **0 failures** (2,800/2,800 valid forms, 6,636/6,636 bitmask immediates, 133/133 invalid rejections, 200,000 sweep, 39,801 round-trips, 31,545 differential perturbations).

### Per-Routine AArch64 Byte Deltas (18 Original → 34 Routines: +27,448 B module)

| Routine | Class | Native Arms | Base (B) | WP19 (B) | Delta (B) | Contract | Vectors |
|---|---|---|---:|---:|---:|---|---:|
| `a64_simd.lookup_tbl` | (b) | 0 | 76 | 84 | +8 | PROVEN (`src/`) | 3 |
| `a64_simd.parse_vec_arr` | (b) | 0 | 244* | 76* | +8* | PROVEN (`src/`) | 12 |
| `a64_simd.parse_vec_lane_sz` | (b) | 0 | 120 | 112 | -8 | PROVEN (`src/`) | 6 |
| `a64_simd.parse_vreg_suffix` | (c) | 0 | 544 | 656 | +112 | PROVEN (`src/`) | via 211 corpus |
| `a64_simd.parse_vlist_suf` | (c) | 0 | 200 | 236 | +36 | PROVEN (`src/`) | via 211 corpus |
| `a64_simd.parse_vlist` | (c) | 0 | 912 | 1,080 | +168 | PROVEN (`src/`) | via 211 corpus |
| `a64_simd.is_fp_scalar` | (a) | 0 | 28 | 40 | +12 | PROVEN (`src/`) | 9 |
| `a64_simd.is_sd` | (a) | 0 | 28 | 40 | +12 | PROVEN (`src/`) | 6 |
| `a64_simd.fp_ftype` | (a) | 0 | 56 | 56 | 0 | PROVEN (`src/`) | 6 |
| `a64_simd.vec_arr_info` | (b) | 0 | 52 | 80 | +28 | PROVEN (`src/`) | 11 |
| `a64_simd.enc_ldst_fp` | (d) | 6 (var shift) | — | 4,728 | +4,728 | deferred (stub PROVEN) | via 211 corpus |
| `a64_simd.enc_scalar_fp3` | (d) | 1 (var shift) | — | 2,372 | +2,372 | deferred (stub PROVEN) | via 211 corpus |
| `a64_simd.enc_scalar_fp2` | (c) | 0 | — | 3,352 | +3,352 | deferred (stub PROVEN) | via 211 corpus |
| `a64_simd.enc_vec_3same` | (d) | 2 (var shift) | — | 4,884 | +4,884 | PROVEN (`src/`) | via 211 corpus |
| `a64_simd.enc_vec_elem` | (c) | 0 | — | 2,628 | +2,628 | PROVEN (`src/`) | via 211 corpus |
| `a64_simd.enc_vec_shift_cmp` | (d) | 5 (var shift) | — | 5,348 | +5,348 | deferred (stub PROVEN) | via 211 corpus |
| `a64_simd.enc_vec_4op` | (c) | 0 | — | 2,556 | +2,556 | deferred (stub PROVEN) | via 211 corpus |
| `a64_simd.enc_vec_2op` | (d) | 12 (var shift) | — | 5,880 | +5,880 | PROVEN (`src/`) | via 211 corpus |
| `a64_simd.enc_vec_modimm` | (d) | 1 (var shift) | — | 2,172 | +2,172 | deferred (stub PROVEN) | via 211 corpus |
| `a64_simd.try_encode` | (c) | 0 | 18,144† | 500 | -17,644 (+16,276 net†) | deferred (stub PROVEN) | 211 corpus |
| `a64_simd.out_freg` | (a) | 0 | 36 | 32 | -4 | PROVEN (`src/`) | 5 |
| `a64_simd.out_vreg` | (b) | 0 | 80 | 92 | +12 | PROVEN (`src/`) | 4 |
| `a64_simd.out_vlane` | (b) | 0 | 104 | 100 | -4 | PROVEN (`src/`) | 4 |
| `a64_simd.out_vlist` | (b) | 0 | 116 | 112 | -4 | PROVEN (`src/`) | 3 |
| `a64_simd.out_v3` | (b) | 0 | 124 | 116 | -8 | PROVEN (`src/`) | 2 |
| `a64_simd.out_v2` | (b) | 0 | 92 | 92 | 0 | PROVEN (`src/`) | 2 |
| `a64_simd.disasm_ldst_fp` | (d) | 4 (var shift) | — | 3,004 | +3,004 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_scalar_fp` | (c) | 0 | — | 2,724 | +2,724 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_crypto_scalar` | (d) | 4 (var shift) | — | 6,760 | +6,760 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_vec_misc` | (d) | 6 (var shift) | — | 3,752 | +3,752 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_vec_elem_red` | (c) | 0 | — | 2,628 | +2,628 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_vec_2reg` | (d) | 2 (var shift) | — | 2,352 | +2,352 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_vec_3op` | (d) | 2 (var shift) | — | 3,092 | +3,092 | PROVEN (`src/`) | via `disasm_fp_simd` |
| `a64_simd.disasm_fp_simd` | (c) | 0 | 14,412† | 116 | -14,296 (+10,812 net†) | PROVEN (`src/`) | 21 (+4,096 stream) |
| **Total (`module a64_simd`)** | | **45 `if_arch`, 0 `if_abi`** | **42,604** | **70,052** | **+27,448** | **27/34 in `src/`, 34/34 both ABIs (+3 sibling)** | **94 (+211/+4,096)** |

*\*`parse_vec_arr` baseline map range (244 B) included its 176 B trailing `.va_tbl` table, now emitted at module-level `_va_tbl` (code delta +8 B). †Net deltas include all split category helpers and local tables (`try_encode` + 9 helpers = +16,276 B; `disasm_fp_simd` + 7 helpers = +10,812 B).*

## WP11 Results (`src/core.asm`)

**Baseline (commit `debddfb`, pre-WP11):**
- `./sapphire` (`--target aapcs64`): **473,640 bytes** (`module core`: **21,452 B**)
- Fixed-input 5-run interleaved median self-compile wall time (pre-WP11 `./sapphire` assembling pre-WP11 `src/sapphire.asm`, emulated under `qemu-aarch64` on x86-64 host):
  - Default self-compile: **0.5472 s** (`[1.0730, 0.8647, 0.5472, 0.5313, 0.5398]`)
  - With `--list`: **2.4162 s** (`[2.2440, 2.2607, 2.5563, 2.5980, 2.4162]`)

**Post-WP11:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **475,544 bytes** (**+1,904 B / +0.40%**; 48.7 KiB headroom under the 512 KiB ceiling)
  - `module core` (40 original → 54 modular routines + tables): `21,452 B` → `23,288 B` (**+1,836 B**)
  - Caller parameter-record edits (`src/ext.asm`: 2 `define_user_label` call sites): **+68 B**
- Fixed-input 5-run interleaved median self-compile wall time (post-WP11 `./sapphire` assembling the **same** pre-WP11 `src/sapphire.asm`; output **100% byte-identical** at `473,640 B`):
  - Default self-compile: **0.5396 s** (`[0.9772, 0.5787, 0.5396, 0.5333, 0.5364]`, **−7.6 ms / −1.39%**)
  - With `--list`: **2.5137 s** (`[2.4324, 2.8388, 2.2884, 2.5137, 3.2043]`, **+97.5 ms / +4.03%**, within run-to-run noise)
- **Interface & structural decisions (only 2 external caller edits total, both in `src/ext.asm`):**
  - **4 `>6`-arg routines → caller-owned parameter records (`frame locals(...)`, pointer in `abi.arg0`):**
    - `core.define_user_label(DefineUserLabelArgs*)` (`DULA_*`, 56 B): updated the 2 native callers in `src/ext.asm` (lines 6202, 7781).
    - `core.parse_include_ex(ParseIncludeArgs*)` (`PIA_*`, 64 B): module-private (`parse_include` wrapper keeps its 5-arg signature unchanged, 0 external caller edits).
    - `core.parse_data_stmt(ParseDataArgs*)` & `core.parse_float_data_stmt(ParseDataArgs*)` (`PDA_*`, 64 B, shared struct): module-private to `parse_file_tokens`.
  - **3 `>2`-register returns → pairwise-distinct portable roles with `assert_distinct` (0 external caller edits):**
    - `core.try_eval_region_param`: `(abi.ret0, abi.arg1, abi.arg2, abi.arg3, abi.arg4)` (`x0..x4` / `rax, rsi, rdx, rcx, r8`).
    - `core.resolve_sym`: `(abi.ret0, abi.arg1, abi.arg2, abi.arg3)` (`x0..x3` / `rax, rsi, rdx, rcx`), matching `expr.eval`.
    - `core.eval_layout_int`: `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` / `rax, rsi, rdx`), matching all callers in `core_abi`, `core_decl`, `shader`, and `frames`.
  - **Modularization:** Split monolithic 2,800-line `parse_file_tokens` into 13 cohesive `PftCtx*` helpers (`pft_handle_inactive`, `pft_handle_cond`, `pft_parse_labels`, `pft_dir_incbin`, `pft_dir_reserve`, `pft_dir_layout`, `pft_dir_inc_imp`, `pft_dir_region`, `pft_dir_emit`, `pft_dir_assert`, `pft_dir_alias`, `pft_dir_export_extern`, `pft_parse_insn`) and split `add_stmt`'s region slow-path into `add_stmt_region` (`tail_invoke` from `add_stmt` so the hot main-stream path stays minimal). Eliminated all dynamic `str/stp [sp, -16]!` pushes in favor of static `frame locals(...)` (`abi.s0..s4` only, leaving `abi.s5`/`r15` free for `pin state`), and used `:=` (copy-if-distinct) everywhere (**0 `if_abi` arms**).
  - **Latent bugs fixed:**
    - `parse_include_ex`: reloaded `is_import` (`a5`) *after* `debug_info.push_exp` (pre-WP11 `core.asm:1918` left `x5` clobbered by `push_exp` when `--defogger` was active on files with `include`, corrupting `is_import` in `parse_file_tokens`).
    - `try_eval_region_param`: restored `ST_CUR_MOD`/`ST_CUR_SCOPE`/`ST_EVAL_REGION` via `t0` without overwriting `a3` (`ok` from `expr.eval`; pre-WP11 `core.asm:750` had `ldp x6, x3, [sp, 16]`, clobbering `x3` with `RP_ARG_SCOPE`).
- **Native arms (4 `if_arch` sites total, 0 `if_abi` sites):**
  - `fmt_mod_disambig`: 1 permanent ISA arm (`udiv`/`msub` vs `xor edx,edx; div` by 10).
  - 3 temporary argument-passing arms for unported WP12/WP13 `>6`-arg callees (`frames.try_expand_mech_insn` in `pft_parse_insn`, `ext.parse_do_block` and `frames.parse_open` in `parse_file_tokens`, using static `outargs 8` / `outargs 32` with zero dynamic stack pushes; to be removed in WP12/WP13).
- **Contracts:**
  - **33/54** self-contained routines contracted directly in `src/core.asm` (up from 9 AArch64-only contracts), PLUS enabled **3** newly-unlocked deferred contracts in `src/core_decl.asm` (`add_const_int`, `find_or_create_region`, `emit_region_into_current`, bringing `core_decl` to 20/27 in `src/`), bringing `src/sapphire.asm` from **312 → 339/339 PROVEN** (0 violated, 0 unproven, 0 findings; byte-identical selfhost `check` vs C17 seed; `tests/test_selfhost.sh` updated to 339).
  - **21/54** remaining routines in `src/core.asm` deferred in `src/` due to uncontracted callees in WP12 (`frames.lookup_const`, blocking `resolve_sym`, `try_eval_region_param`, `eval_layout_int`, `layout_address_regions`, and transitively `expr.eval`, `shader.*`, `core_emit.validate_match_cases`, `a64_enc.enc_*`) and WP16 (`x86_enc.is_reg`, blocking `is_reserved`, `alloc_unique_mod_name`, `define_user_label`, and transitively `core_decl.add_cli_define`, `parse_enum_decl`, `shader.emit_as`), plus `parse_file_tokens`/`parse_include*` calling WP12/13/16/19/20.
  - **54/54** routines in `src/core.asm` verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `--target aapcs64` and `--target sysv_x64` (selfhost `check` + C17 seed) via `tests/difftest/test_wp11_contracts.sh` (integrated into `tests/difftest/run.sh`).
- **Differential execution (`tests/difftest/specs/wp11_*.spec`, 39 specs covering all 39 returning routines, 89 vectors):** All 89 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP11 native AArch64 in `tests/difftest/ref/core_a64.asm`, with `ref_wrap` adapters for parameter-record routines) modes. (Difftest caught a real `sysv_x64` `rdx` collision between `a2` and `abi.ret1` in `fmt_mod_disambig`, fixed by using `abi.s2` + `assert_distinct`.)
- **Repo-wide byte-identity & diagnostic sweep (pre-WP11 vs post-WP11 `./sapphire`):**
  - **6/6** major multi-output targets (`pre-WP11 src/sapphire.asm` [`.bin`, `--list`, `--map`, `expand`, `--deps`], `tools/kdb/main.asm` [`.bin`, `--list`, `--map`, `--defogger`], `examples/gpu/aquarium.asm` RDNA2 `--prune` [4.51 MiB `.bin`, `--list`, `--map`, `--defogger`], `obj_mod.asm` `elf64-obj` + `--defogger`, `addr_near_obj.asm` `elf64-obj` on `sysv_x64` & `aapcs64`): **100% byte-identical**.
  - Full repo sweep across `examples/`, `tests/fixtures/`, `tools/` (`--target aapcs64` & `--target sysv_x64`): **481/481** positive assemblies byte-identical, **345/345** negative diagnostics byte-identical, **0 mismatches**.

### Per-Routine AArch64 Byte Deltas (40 Original → 54 Modular Routines: +1,836 B module total)

| Routine | Class | Native Arms | Base (B) | WP11 (B) | Delta (B) | Contract |
|---|---|---|---:|---:|---:|---|
| `core.fatal_limit` | (b) | none | 20 | 36 | +16 | PROVEN (`src/`) |
| `core.mod_ptr` | (a) | none | 16 | 20 | +4 | PROVEN (`src/`) |
| `core.sym_ptr` | (a) | none | 16 | 20 | +4 | PROVEN (`src/`) |
| `core.stmt_ptr` | (a) | none | 16 | 20 | +4 | PROVEN (`src/`) |
| `core.reg_ptr` | (a) | none | 16 | 20 | +4 | PROVEN (`src/`) |
| `core.cur_stmt_count` | (b) | none | 44 | 48 | +4 | PROVEN (`src/`) |
| `core.cur_stmt_ptr` | (b) | none | 40 | 52 | +12 | PROVEN (`src/`) |
| `core.mark_org_blocked` | (a) | none | 24 | 24 | 0 | PROVEN (`src/`) |
| `core.emit_obj_reloc` | (b) | none | 148 | 156 | +8 | PROVEN (`src/`) |
| `core.symbol_needs_reloc` | (b) | none | 104 | 176 | +72 | PROVEN (`src/`) |
| `core.is_directive` | (b) | none | 624* | 72* | -552 | PROVEN (`src/`) |
| `core.is_reserved` | (a) | none | 60 | 52 | -8 | deferred (WP16) |
| `core.find_mod_alias` | (b) | none | 92 | 108 | +16 | PROVEN (`src/`) |
| `core.bind_mod_alias` | (b) | none | 108 | 112 | +4 | PROVEN (`src/`) |
| `core.find_mod_by_canon_name` | (a) | none | 92 | 84 | -8 | PROVEN (`src/`) |
| `core.fmt_mod_disambig` | (d) | 1 (`udiv`/`div` 10) | 168 | 184 | +16 | PROVEN (`src/`) |
| `core.alloc_unique_mod_name` | (b) | none | 156 | 160 | +4 | deferred (WP16) |
| `core.find_mod_in_scope` | (b) | none | 220 | 252 | +32 | PROVEN (`src/`) |
| `core.find_mod_by_name` | (a) | none | 52 | 44 | -8 | PROVEN (`src/`) |
| `core.find_ordinary_sym` | (b) | none | 148 | 184 | +36 | PROVEN (`src/`) |
| `core.find_local_sym` | (b) | none | 148 | 184 | +36 | PROVEN (`src/`) |
| `core.try_eval_region_param` | (c) | none | 348 | 364 | +16 | deferred (WP12) |
| `core.resolve_alias_sym` | (b) | none | 152 | 164 | +12 | PROVEN (`src/`) |
| `core.resolve_sym` | (c) | none | 1,720* | 1,360* | -360 | deferred (WP12) |
| `core.add_sym` | (b) | none | 216 | 260 | +44 | PROVEN (`src/`) |
| `core.add_stmt` (+`add_stmt_region`) | (c) | none | 380 | 440 | +60 | PROVEN (`src/`) |
| `core.create_priv_label` | (b) | none | 32 | 28 | -4 | PROVEN (`src/`) |
| `core.place_priv_label` | (b) | none | 72 | 68 | -4 | PROVEN (`src/`) |
| `core.emit_insn_stmt` | (b) | none | 72 | 68 | -4 | PROVEN (`src/`) |
| `core.define_user_label` | (c) | none | 480* | 308* | -172 | deferred (WP16) |
| `core.reset_const_caches` | (a) | none | 56 | 68 | +12 | PROVEN (`src/`) |
| `core.eval_layout_int` | (b) | none | 172* | 128* | -44 | deferred (WP12) |
| `core.skip_eol` | (b) | none | 96 | 104 | +8 | PROVEN (`src/`) |
| `core.expect_eol` | (b) | none | 184* | 140* | -44 | PROVEN (`src/`) |
| `core.parse_include` | (c) | none | 12 | 64 | +52 | deferred (WP12/13/16) |
| `core.parse_include_ex` | (c) | none | 956* | 800* | -156 | deferred (WP12/13/16) |
| `core.parse_file_tokens` (+13 `pft_*`) | (c) | 3 temp (`if_arch` >6-arg) | 12,256* | 10,988* | -1,268 | 2 `src/` + 12 deferred |
| `core.parse_data_stmt` | (c) | none | 616* | 528* | -88 | PROVEN (`src/`) |
| `core.parse_float_data_stmt` | (c) | none | 780* | 740* | -40 | PROVEN (`src/`) |
| `core.layout_address_regions` | (c) | none | 380 | 476 | +96 | deferred (WP12) |
| **Total (`module core` incl. tables)** | | **1 perm + 3 temp `if_arch`, 0 `if_abi`** | **21,452** | **23,288** | **+1,836** | **33 `src/` + 21 mock = 54/54** |

*\*Baseline sizes for `is_directive`, `resolve_sym`, `define_user_label`, `eval_layout_int`, `expect_eol`, `parse_include_ex`, `parse_file_tokens`, `parse_data_stmt`, and `parse_float_data_stmt` included their trailing local string tables, now placed under module-level `_d_*`/`_kw_*`/`_m_*` labels; total module size including all string/pointer tables is `21,452 B → 23,288 B` (`+1,836 B`).*

## WP16 Results (`src/x86_enc.asm`)

**Baseline (commit `debddfb`, pre-WP16):**
- `./sapphire` (`--target aapcs64`): **473,640 bytes**
- `module x86_enc` (code + tables): **40,976 bytes**

**Post-WP16:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **483,360 bytes** (**+9,720 B / +2.05%**; 40.9 KiB headroom below the 512 KiB ceiling; matches `module x86_enc` delta `40,976 B → 50,696 B` to the exact byte, 0 B external caller delta)
- **Fixed-input 5-run interleaved timing (pre-WP16 vs post-WP16 `./sapphire`, emulated under `qemu-aarch64` on x86-64 host, identical inputs & byte-identical outputs):**
  - `tools/kdb/main.asm` (`--target sysv_x64`, 794,680 B): `2.5997 s → 2.2964 s` (`-11.7%`, within/better than concurrent-load noise)
  - `examples/gpu/aquarium.asm` (`--target sysv_x64 --gpu amd_rdna2 --prune`, 4,509,696 B): `1.6197 s → 1.6050 s` (`-0.9%`)
  - `src/sapphire.asm` (`--target aapcs64`, 483,416 B): `0.7631 s → 0.7888 s` (`+3.4%`)
- **Interface & structural decisions (0 external caller edits across `src/core.asm`, `src/core_abi.asm`, `src/core_emit.asm`, `src/core_gc.asm`, `src/x86_x87.asm`, `src/x86_simd.asm`, `src/advise_rules.asm`):**
  - Preserved all 20 public routine signatures and all exported constants/tables unchanged.
  - Mapped 3-register return `encode_stmt(stmt*, emit_mode) -> (size, ok, needs_widen)` to pairwise-distinct `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` on `aapcs64`, `rax, rsi, rdx` on `sysv_x64`) with `assert_distinct`, matching `src/core_emit.asm`'s existing portable call sites with 0 caller edits.
  - Split monolithic 7,000-line `encode_stmt` into 9 cohesive category helpers (`enc_zero_op`, `enc_branches`, `enc_mov`, `enc_alu_grp1`, `enc_test_lea_shift`, `enc_3op_1op_gp`, `enc_ext2_gp`, `enc_io_imul_bt_avx512`, `enc_sys_1op`) sharing a 336-byte stack-allocated `XEncCtx` (`XEC_*`) and uniform `XRES_*` status convention, dispatched in exact original order around `x86_simd.try_encode`. Keeps every routine well below the C17 seed's 8192-step contract-analysis budget and eliminates all dynamic `str/stp [sp, -16]!` pushes in favor of static `frame locals(...)` (`abi.s0..s4` only, reserving `abi.s5`/`r15` for `pin state`).
  - Promoted `encode_stmt`'s trailing mnemonic string/lookup tables (7,168 B, unchanged) to module-level labels (`_k_*`, `_m_*`, `_*_tbl`) addressed via `addr.near`.
- **Native arms:** **0 `if_arch` arms and 0 `if_abi` arms** across all 29 routines in `src/x86_enc.asm` (100% pure `do portable`). Used `:=` (static-binding-elided copy) instead of `if_abi sysv_x64` moves, rewrote all 69 `csel`/`cset`/`cinc` sites as structured `if … else … end`, and replaced the sole variable shift (`cmpxchg8b`/`16b` size `8 << is_16b`) with a portable `if`.
- **Contracts:**
  - **19/29** self-contained routines contracted unconditionally in `src/x86_enc.asm` (`parse_reg`, `is_reg`, `reg_size`, `is_gp_sz`, `check_mem_sz`, `is_gp`, `parse_cc`, `parse_x86_mem`, `parse_insn`, `cand_consider`, `build_cand`, `es_init`, `es_apply_osize`, `es_apply_rm_reg`, `es_apply_reg_fld`, `es_apply_rm_mem`, `imm_fits_sz`, `imm_fits_s8_for_sz`, `enc_zero_op`), bringing `src/sapphire.asm` from **312 → 331/331 PROVEN** (0 violated, 0 unproven, 0 findings; byte-identical C17 seed vs selfhost; `tests/test_selfhost.sh` updated to 331).
  - **10/29** deferred in `src/x86_enc.asm` (`resolve_mem`, `enc_branches`, `enc_mov`, `enc_alu_grp1`, `enc_test_lea_shift`, `enc_3op_1op_gp`, `enc_ext2_gp`, `enc_io_imul_bt_avx512`, `enc_sys_1op`, `encode_stmt`) due to uncontracted callees (`expr.eval`, `core.symbol_needs_reloc`, `core.emit_obj_reloc`, `x86_simd.try_encode`). All **29/29** routines verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `sysv_x64` and `aapcs64` in `tests/difftest/test_wp16_x86_enc.sh`.
  - Deferred WP15 contracts in `src/x86_x87.asm` (`emit_fixed_x87`, `emit_mem_x87`, `try_encode`) and `src/x86_dis.asm` (`disasm_vex`, `disasm_0f`, `disasm_one`, `disasm_buffer`) all still call uncontracted `x86_simd.*` routines (`finish_cand`, `apply_rm_op`, `disasm_simd_op`) and therefore remain deferred until WP17.
- **Differential execution:** 10 `.spec` files (`tests/difftest/specs/x86_enc_*.spec`, **104 vectors**) pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved `tests/difftest/ref/x86_enc_a64.asm`) modes, plus `tests/difftest/test_wp16_x86_enc.sh` verifying **209 x86-64 instructions (815 B)** and **23 x86-16 instructions (49 B)** lexed, parsed (`parse_insn`), and encoded (`encode_stmt`) byte-identically across `sysv_x64` NATIVE == `aapcs64` EMULATED == preserved reference.
- **Byte-identity sweep & full ISA audits:**
  - Pre-WP16 vs post-WP16 `./sapphire` sweep: **58/58** x86 `.asm` entry points across the repo (incl. `tools/kdb/main.asm`, `examples/gpu/aquarium.asm`, `tests/fixtures/boot.asm`, `tests/spine/sapphire.asm`, `examples/`, `tests/fixtures/`, `tests/std/`) are **100% byte-identical**, and **159/159** negative x86 fixtures produce **100% byte-identical** diagnostics.
  - `bash tests/test_isa_x86_gp.sh --full`: **0 failures** (4,077/4,077 valid, 148/148 invalid, 61,039 decode sweep probes, 73,688 differential acceptance perturbations).
  - `bash tests/test_isa_x86_simd.sh --full`: **0 failures** (8,264/8,264 positive, 92/92 negative, 20,638 decode sweep probes, 180,104 differential acceptance cases).

### Per-Routine AArch64 Byte Deltas (20 Original → 29 Routines: +9,720 B total)

| Routine | Class | Native Arms | Base (B) | WP16 (B) | Delta (B) | Contract | Vectors |
|---|---|---|---:|---:|---:|---|---:|
| `x86_enc.parse_reg` | (b) | none | 372 | 440 | +68 | PROVEN (`src/`) | 30 |
| `x86_enc.is_reg` | (a) | none | 24 | 32 | +8 | PROVEN (`src/`) | 6 |
| `x86_enc.reg_size` | (a) | none | 80 | 88 | +8 | PROVEN (`src/`) | 9 |
| `x86_enc.is_gp_sz` | (a) | none | 48 | 72 | +24 | PROVEN (`src/`) | 8 |
| `x86_enc.check_mem_sz` | (a) | none | 28 | 40 | +12 | PROVEN (`src/`) | 4 |
| `x86_enc.is_gp` | (a) | none | 28 | 32 | +4 | PROVEN (`src/`) | 5 |
| `x86_enc.parse_cc` | (b) | none | 656* | 656* | 0 | PROVEN (`src/`) | 16 |
| `x86_enc.parse_x86_mem` | (c) | none | 1,100* | 1,284* | +184 | PROVEN (`src/`) | via corpus |
| `x86_enc.parse_insn` | (c) | none | 1,768* | 2,000* | +232 | PROVEN (`src/`) | 232 corpus |
| `x86_enc.cand_consider` | (b) | none | 112 | 156 | +44 | PROVEN (`src/`) | 6 |
| `x86_enc.build_cand` | (b) | none | 1,280* | 1,636* | +356 | PROVEN (`src/`) | via corpus |
| `x86_enc.es_init` | (b) | none | 76 | 84 | +8 | PROVEN (`src/`) | via corpus |
| `x86_enc.es_apply_osize` | (b) | none | 96 | 96 | 0 | PROVEN (`src/`) | via corpus |
| `x86_enc.es_apply_rm_reg` | (b) | none | 104 | 112 | +8 | PROVEN (`src/`) | via corpus |
| `x86_enc.es_apply_reg_fld` | (b) | none | 96 | 104 | +8 | PROVEN (`src/`) | via corpus |
| `x86_enc.es_apply_rm_mem` | (b) | none | 184 | 240 | +56 | PROVEN (`src/`) | via corpus |
| `x86_enc.resolve_mem` | (c) | none | 1,984* | 2,348* | +364 | deferred (stub PROVEN) | via corpus |
| `x86_enc.imm_fits_sz` | (b) | none | 120 | 144 | +24 | PROVEN (`src/`) | 10 |
| `x86_enc.imm_fits_s8_for_sz` | (b) | none | 68 | 92 | +24 | PROVEN (`src/`) | 10 |
| `x86_enc.enc_zero_op` | (b) | none | — | 524 | +524 | PROVEN (`src/`) | via corpus |
| `x86_enc.enc_branches` | (c) | none | — | 3,224 | +3,224 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_mov` | (c) | none | — | 3,176 | +3,176 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_alu_grp1` | (c) | none | — | 1,628 | +1,628 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_test_lea_shift` | (c) | none | — | 3,140 | +3,140 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_3op_1op_gp` | (c) | none | — | 4,528 | +4,528 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_ext2_gp` | (c) | none | — | 5,416 | +5,416 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_io_imul_bt_avx512` | (c) | none | — | 5,080 | +5,080 | deferred (stub PROVEN) | via corpus |
| `x86_enc.enc_sys_1op` | (c) | none | — | 4,100 | +4,100 | deferred (stub PROVEN) | via corpus |
| `x86_enc.encode_stmt` | (c) | none | 30,316† | 616 | -29,700 (+8,284 net†) | deferred (stub PROVEN) | 232 corpus |
| **Total (`module x86_enc`)** | | **0 `if_arch` + 0 `if_abi`** | **40,976** | **50,696** | **+9,720** | **19/29 in `src/`, 29/29 both ABIs** | **104 (+232)** |

*\*Includes local trailing string/lookup tables (`reg_tbl` = 2,436 B, `.cc_tbl`, `.m_*`, and `_k_*`/`_*_tbl` = 7,168 B, all unchanged). †Net delta for `encode_stmt` + its 9 split category helpers (excluding unchanged 7,168 B trailing mnemonic/lookup tables) is `23,148 B → 31,432 B` (`+8,284 B`).*

---

## WP12 Results (`src/frames.asm`)

**Baseline (commit `3b01322`, pre-WP12):**
- `./sapphire` (`--target aapcs64`): **512,720 bytes** (`module frames`: **13,064 B**)

**Post-WP12:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **515,096 bytes** (**+2,376 B / +0.46%**)
  - `module frames` (24 original → 31 modular routines + tables): `13,064 B` → `15,248 B` (**+2,184 B**)
  - Caller parameter-record edits (`src/core.asm` ×2, `src/ext.asm` ×4): **+192 B**
- **Timing:** Fixed-input timing benchmark skipped per owner process update (`frames.asm` is not a hot path).
- **Interface & structural decisions:**
  - **`parse_open` / `parse_open_portable` / `parse_open_impl(ParseOpenArgs*)` (`POA_*`, 88 B):** Replaced the 8-register + 2-stack-arg signature and `x10` fall-through with a single `ParseOpenArgs*` parameter record (`parse_open` sets `POA_PORTABLE=0; tail_invoke parse_open_impl`; `parse_open_portable` sets `POA_PORTABLE=1; tail_invoke parse_open_impl`). Updated `src/core.asm` (`parse_file_tokens`, removing the temporary `if_arch` arm and reducing `outargs 32 → outargs 8` for WP13's `ext.parse_do_block`) and `src/ext.asm` (`ext_parse_port_frame`).
  - **`try_expand_mech_insn(MechArgs*)` (`MA_*`, 56 B):** Replaced the 7-arg signature with a `MechArgs*` parameter record. Removed the temporary `if_arch` arm and `outargs 8` in `src/core.asm` (`pft_parse_insn`), and updated the 3 native callers in `src/ext.asm`.
  - **`emit_a64_pair(EmitA64PairArgs*)` (`EPA_*`, 56 B):** Replaced the module-private 7-arg signature with a stack-allocated parameter record inside `emit_prologue` / `emit_epilogue`.
  - **3-register returns (`parse_mech_gp_reg`, `try_eval_const_quiet`):** Mapped to pairwise-distinct `(abi.ret0, abi.arg1, abi.arg2)` (`x0..x2` / `rax, rsi, rdx`) with `assert_distinct`.
  - **Modularization:** Split `parse_open_impl` into `parse_open_save` and `parse_open_locals` helpers, and split `try_expand_mech_insn` into `mech_expand_addr_ldsym`, `mech_expand_movi`, `mech_expand_calltail`, `mech_expand_vcall`, and `mech_expand_systrap` sharing a stack-allocated `MechCtx` (`MCX_*`, 96 B). Eliminated all dynamic `stp/ldp [sp, -16]!` pushes and used only `abi.s0..s4` (leaving `abi.s5`/`r15` free for `pin state`).
  - **Contract fix in `src/core.asm`:** Added missing `outputs abi.ret0` to `core.emit_insn_stmt` (it returns `Stmt*` from `add_stmt`, consumed by `frames.emit_synth_str` / `mech_expand_calltail`).
- **Native arms (2 `if_arch` sites total, 0 `if_abi` sites — `:=` used everywhere):**
  - `buf_u64`: 1 `if_arch` arm (`udiv`/`msub` vs `xor edx, edx; div` by 10).
  - `parse_open_save`: 1 `if_arch` arm (`1 << reg_num` via `lsl` vs `shl cl`).
  - All other 29 routines have **0 native arms** (`a64_fits_single_mov` and `mech_expand_movi` use constant `<<= 16` / `>>= 16` lane shifts; all 17 `csel`/`cset` sites rewritten with structured `if … else … end`).
- **Contracts (`src/sapphire.asm`: 388 → 477/477 PROVEN, +89 contracts, 0 violated, 0 unproven, 0 findings, seed == selfhost byte-for-byte):**
  - `src/frames.asm`: **31/31** unconditionally contracted and PROVEN directly in `src/` (and verified on both `--target aapcs64` and `--target sysv_x64` in `tests/difftest/test_wp12_contracts.sh`).
  - Unlocked and enabled **58** previously-deferred contracts across 9 sibling files:
    - `src/core.asm` (+17 → **50/54**; only `parse_include`, `parse_include_ex`, `pft_dir_inc_imp`, `parse_file_tokens` remain deferred to WP13/WP20)
    - `src/expr.asm` (+1 `eval` → **17/17**, 100%)
    - `src/core_abi.asm` (+3 → **15/17**; only `parse_dll_import`, `parse_pin_decl` remain deferred to WP13)
    - `src/core_decl.asm` (+6 → **26/27**; only `parse_struct_decl` remains deferred to WP20b)
    - `src/shader.asm` (+3 → **15/15**, 100%)
    - `src/core_emit.asm` (+1 `validate_match_cases` → **11/16**; 5 remain deferred to WP13/WP17)
    - `src/a64_enc.asm` (+11 → **35/35**, 100%)
    - `src/a64_simd.asm` (+7 → **34/34**, 100%)
    - `src/x86_enc.asm` (+9 → **28/29**; only `encode_stmt` remains deferred to WP17)
  - Updated `tests/test_selfhost.sh` (`388 → 477`) and removed duplicated deferred-contract injections from `test_wp9_contracts.sh`, `test_wp10_contracts.sh`, `test_wp11_contracts.sh`, `test_wp14_contracts.sh`, `test_wp16_x86_enc.sh`, `test_wp18b_a64_enc.sh`, and `test_wp19_a64_simd.sh`.
- **Differential execution (`tests/difftest/specs/wp12_*.spec`, 15 specs, 144 vectors):** All 144 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP12 `tests/difftest/ref/frames_a64.asm`, with `ref_wrap` adapters in `tests/difftest/fixtures/wp12/call_ref.asm`) modes.
- **Byte-identity verification (pre-WP12 vs post-WP12 `./sapphire`):**
  - Pre-WP12 `src/sapphire.asm` (`--target aapcs64`): `.bin` (512,720 B), `expand` (7,332,212 B), and `--map` (170,290 B) **100% byte-identical**.
  - `tools/kdb/main.asm` (`--target sysv_x64`): `.bin` (794,680 B), `expand` (60,611 B), and `--map` (170,831 B) **100% byte-identical**.
  - All 141 `tests/fixtures/portable/*.asm` × 2 ABIs: 90/90 positive binaries, 90/90 `expand` outputs, and 192/192 negative diagnostics **100% byte-identical**.

### Per-Routine AArch64 Byte Deltas (24 Original → 31 Modular Routines: +2,184 B module total)

| Routine | Class | Native Arms | Base (B) | WP12 (B) | Delta (B) | Contract |
|---|---|---|---:|---:|---:|---|
| `frames.add_const` | (b) | 0 | 104 | 104 | 0 | PROVEN (`src/`) |
| `frames.lookup_const` | (c) | 0 | 132 | 160 | +28 | PROVEN (`src/`) |
| `frames.buf_cstr` | (a) | 0 | 24 | 40 | +16 | PROVEN (`src/`) |
| `frames.buf_u64` | (d) | 1 (`udiv`/`div` 10) | 72 | 104 | +32 | PROVEN (`src/`) |
| `frames.emit_synth_str` | (c) | 0 | 208* | 164* | -44 | PROVEN (`src/`) |
| `frames.parse_a64_dreg` | (b) | 0 | 116 | 172 | +56 | PROVEN (`src/`) |
| `frames.parse_save_reg` | (b) | 0 | 160 | 188 | +28 | PROVEN (`src/`) |
| `frames.emit_a64_pair` | (c) | 0 | 232 | 220 | -12 | PROVEN (`src/`) |
| `frames.emit_a64_single` | (b) | 0 | 132 | 136 | +4 | PROVEN (`src/`) |
| `frames.emit_prefix_u64` | (a) | 0 | 88 | 88 | 0 | PROVEN (`src/`) |
| `frames.emit_prefix_str` | (a) | 0 | 88 | 88 | 0 | PROVEN (`src/`) |
| `frames.emit_x64_xmm` | (c) | 0 | 192 | 204 | +12 | PROVEN (`src/`) |
| `frames.emit_prologue` | (c) | 0 | 652 | 896 | +244 | PROVEN (`src/`) |
| `frames.emit_epilogue` | (c) | 0 | 652 | 880 | +228 | PROVEN (`src/`) |
| `frames.is_portable_save_role` | (a) | 0 | 256 | 292 | +36 | PROVEN (`src/`) |
| `frames.parse_open` | (a) | 0 | 8 | 12 | +4 | PROVEN (`src/`) |
| `frames.parse_open_portable` | (a) | 0 | 4 | 12 | +8 | PROVEN (`src/`) |
| `frames.parse_open_save` | (d) | 1 (`1 << r` var shift) | — | 1,192 | +1,192 | PROVEN (`src/`) |
| `frames.parse_open_locals` | (c) | 0 | — | 972 | +972 | PROVEN (`src/`) |
| `frames.parse_open_impl` | (c) | 0 | 3,516* | 1,368* | -2,148 (+16 net†) | PROVEN (`src/`) |
| `frames.buf_hex` | (b) | 0 | 96 | 128 | +32 | PROVEN (`src/`) |
| `frames.parse_mech_gp_reg` | (b) | 0 | 284 | 312 | +28 | PROVEN (`src/`) |
| `frames.format_tok_span` | (c) | 0 | 424 | 544 | +120 | PROVEN (`src/`) |
| `frames.a64_fits_single_mov` | (b) | 0 | 132 | 144 | +12 | PROVEN (`src/`) |
| `frames.try_eval_const_quiet` | (b) | 0 | 140 | 140 | 0 | PROVEN (`src/`) |
| `frames.mech_expand_addr_ldsym` | (c) | 0 | — | 500 | +500 | PROVEN (`src/`) |
| `frames.mech_expand_movi` | (c) | 0 | — | 960 | +960 | PROVEN (`src/`) |
| `frames.mech_expand_calltail` | (c) | 0 | — | 1,100 | +1,100 | PROVEN (`src/`) |
| `frames.mech_expand_vcall` | (c) | 0 | — | 920 | +920 | PROVEN (`src/`) |
| `frames.mech_expand_systrap` | (c) | 0 | — | 392 | +392 | PROVEN (`src/`) |
| `frames.try_expand_mech_insn` | (c) | 0 | 4,767* | 1,008* | -3,759 (+113 net†) | PROVEN (`src/`) |
| **Total (`module frames` incl. tables)** | | **2 `if_arch`, 0 `if_abi`** | **13,064** | **15,248** | **+2,184** | **31/31 in `src/` (+58 sibling = +89)** |

*\*Baseline sizes for `emit_synth_str`, `parse_open_impl`, and `try_expand_mech_insn` included trailing local string literals, now placed under module-level `_s_frame_file`, `_po_*`, and `_tm_*` labels. †Net code+table deltas across `parse_open_impl` + helpers (`+16 B`) and `try_expand_mech_insn` + helpers (`+113 B`) exclude unchanged module string tables.*

## WP20b Results (`src/advise_contracts.asm`)

**Baseline (commit `3b01322`, pre-WP20b):**
- `./sapphire` (`--target aapcs64`): **512,720 bytes** (`module advise_contracts`: **18,519 B**)

**Post-WP20b:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **515,784 bytes** (**+3,064 B / +0.60%**; matches `module advise_contracts` delta `18,519 B → 21,583 B` to the exact byte, 0 B external caller delta).
- **Fixed-input 3-run interleaved timing (pre-WP20b vs post-WP20b `./sapphire`, emulated under `qemu-aarch64` on x86-64 host, byte-identical outputs):**
  - `check --target aapcs64 --contracts` on pre-WP20b `src/sapphire.asm` (388 contracts): `4.9162 s → 3.2957 s` (**−33.0% faster**)
  - `check --target sysv_x64 --contracts` on `tools/kdb/main.asm` (1,367 contracts): `19.1440 s → 12.1283 s` (**−36.6% faster**)
  - `build --target aapcs64` on pre-WP20b `src/sapphire.asm` (5-run median): `0.6746 s → 0.6616 s` (**−1.9%**)
  - *Speedup source:* 4× unrolling (32 B/iter, since `CS_SIZE = 864 = 27 × 32`) of the per-contract `states[]` zeroing loop and `cstate_copy`.
- **Interface & structural decisions (0 external caller edits across `src/core_decl.asm` and `src/advise.asm`):**
  - Preserved both external entry points (`maybe_record_cb_field`, `check_contracts`) and the externally referenced string label `xm_ptest` (`src/advise.asm:2535`) unchanged.
  - Converted module-private 7-arg `print_contract_line` (8 internal callers) to a 56-byte caller-owned parameter record (`PrintContractLineArgs`, `PCLA_*`).
  - Isolated all 5 calls to legacy 9-arg `advise.push_finding` behind a single module-private adapter `cc_push_finding(PushFindingArgs*)` (1 temporary `if_arch` arm to be reconciled when WP20a lands).
  - Converted recursive `find_cb_field_for_expr` to iterative DFS with a static 32-entry stack in `frame locals(...)` so `stack_max` is statically bounded and strictly proven on both ABIs.
  - Split monolithic 3,200-line `check_contracts` into 12 cohesive helpers (`cc_enqueue_merge`, `cc_apply_call_effects`, `cc_do_ret`, `cc_propagate`, `cc_step_a64_ctrl`, `cc_step_a64_mem`, `cc_step_a64_gen`, `cc_step_x86_ctrl`, `cc_step_x86_mem`, `cc_step_x86_gen`, `cc_try_jumptable`, `cc_eval_and_report`) sharing a 1,184-byte stack-allocated `ContractCheckCtx` (`CCC_*`), using only `abi.s0..s4` (leaving `abi.s5`/`r15` free for `pin state`) and eliminating all dynamic `str/stp [sp, -16]!` pushes.
- **Native arms (23 `if_arch` sites total, 0 `if_abi` sites):**
  - 22 single-instruction `1 << reg_num` variable-shift arms (`lsl @t0, @t0, @cnt` vs `shl @t0, cl` using `cnt @ abi.arg3`, zero stack traffic) across 7 routines (`cstate_save_slot`:2, `cstate_try_restore`:2, `check_unsp_a64_reads`:1, `cc_step_a64_mem`:9, `cc_step_a64_gen`:5, `cc_step_x86_mem`:2, `cc_step_x86_gen`:1).
  - 1 temporary `if_arch` adapter arm in `cc_push_finding` for legacy `advise.push_finding`.
  - All other 31 routines have **0 native arms**.
- **Contracts:**
  - **26/39** self-contained routines contracted unconditionally in `src/advise_contracts.asm`, bringing `src/sapphire.asm` from **388 → 414/414 PROVEN** (0 violated, 0 unproven, 0 findings; byte-identical C17 seed vs selfhost; `tests/test_selfhost.sh` updated to 414).
  - **13/39** deferred in `src/advise_contracts.asm` (calling uncontracted `advise.*`, ported concurrently in WP20a): **39/39** verified **PROVEN (0 violated, 0 unproven, 0 findings, seed==selfhost byte-identical)** on both `aapcs64` and `sysv_x64` in `tests/difftest/test_wp20b_advise_contracts.sh` (using `gen_env.py`).
- **Differential execution (`tests/difftest/specs/wp20b_*.spec`, 12 specs, 47 vectors):** All 47 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP20b native AArch64 in `tests/difftest/ref/advise_contracts_a64.asm`) modes.
- **Byte-identity verification (old vs new `./sapphire`, `check --contracts`):**
  - `src/sapphire.asm` (pre-WP20b 388/388 and post-WP20b 414/414, plus seed == selfhost), `tools/kdb/main.asm` (1,367/1,367), all 37 KDB entry points (`tests/kdb/test_advise_gate.sh`), `std/simd/` (x86-64 + AArch64), `std/gpu/` (4 modules × 2 ABIs), `tests/std/`, `tests/fixtures/` (45/45 checked, 0 mismatches), `tests/test_advise_callbacks.sh` (29/29), and `tests/test_seed_advise_callbacks.sh` (15/15).

### Per-Routine AArch64 Byte Deltas (26 Original → 39 Routines: +3,064 B module total)

| Routine | Class | Native Arms | Base (B) | WP20b (B) | Delta (B) | Contract | Vectors |
|---|---|---|---:|---:|---:|---|---:|
| `find_contract_for_sym` | (b) | 0 | 124 | 140 | +16 | PROVEN (`src/`) | via advise |
| `find_adv_annot_at` | (c) | 0 | 272 | 328 | +56 | PROVEN (`src/`) | via advise |
| `parse_mod_sym_from_text` | (b) | 0 | 332 | 436 | +104 | PROVEN (`src/`) | 7 |
| `find_call_contract_at` | (c) | 0 | 84 | 80 | -4 | PROVEN (`src/`) | via advise |
| `maybe_record_cb_field` | (c) | 0 | 176 | 200 | +24 | PROVEN (`src/`) | via advise |
| `contract_satisfies_callback` | (b) | 0 | 232 | 344 | +112 | PROVEN (`src/`) | 11 |
| `lookup_cb_field` | (b) | 0 | 124 | 140 | +16 | PROVEN (`src/`) | via advise |
| `find_cb_field_for_expr` | (c) | 0 | 200 | 272 | +72 | PROVEN (`src/`) | via advise |
| `resolve_cb_field_contract` | (c) | 0 | 72 | 64 | -8 | PROVEN (`src/`) | via advise |
| `cstate_clear_reg_sym` | (b) | 0 | 44 | 64 | +20 | PROVEN (`src/`) | 3 |
| `cstate_invalidate_slot` | (b) | 0 | 80 | 100 | +20 | PROVEN (`src/`) | 3 |
| `cstate_save_slot` | (d) | 2 (var shift) | 156 | 192 | +36 | PROVEN (`src/`) | 6 |
| `cstate_try_restore` | (d) | 2 (var shift) | 200 | 232 | +32 | PROVEN (`src/`) | 4 |
| `cstate_copy` | (b) | 0 | 28 | 60 | +32 | PROVEN (`src/`) | 1 |
| `cstate_define` | (a) | 0 | 76 | 92 | +16 | PROVEN (`src/`) | 2 |
| `cstate_clobber` | (a) | 0 | 76 | 92 | +16 | PROVEN (`src/`) | 2 |
| `check_unsp_a64_reads` | (d) | 1 (var shift) | 144 | 160 | +16 | PROVEN (`src/`) | 2 |
| `check_unsp_x86_reads` | (b) | 0 | 360 | 344 | -16 | deferred (stub PROVEN) | via advise |
| `apply_callee_state` | (c) | 0 | 132 | 152 | +20 | PROVEN (`src/`) | 2 |
| `cstate_merge` | (b) | 0 | 504 | 668 | +164 | PROVEN (`src/`) | 4 |
| `print_contract_line` | (c) | 0 | 264 | 240 | -24 | PROVEN (`src/`) | via advise |
| `verify_cb_store` | (b) | 0 | 128 | 156 | +28 | PROVEN (`src/`) | via advise |
| `verify_data_item_against_cb` | (b) | 0 | 144 | 168 | +24 | deferred (stub PROVEN) | via advise |
| `find_cb_field_at_off` | (c) | 0 | 148 | 168 | +20 | PROVEN (`src/`) | via advise |
| `cc_push_finding` | (d) | 1 (temp adapter) | — | 68 | +68 | deferred (stub PROVEN) | via advise |
| `check_callback_vtables` | (c) | 0 | 960 | 1,028 | +68 | deferred (stub PROVEN) | via advise |
| `cc_enqueue_merge` | (b) | 0 | — | 132 | +132 | PROVEN (`src/`) | via advise |
| `cc_apply_call_effects` | (b) | 0 | — | 308 | +308 | PROVEN (`src/`) | via advise |
| `cc_do_ret` | (a) | 0 | — | 192 | +192 | PROVEN (`src/`) | via advise |
| `cc_propagate` | (b) | 0 | — | 188 | +188 | PROVEN (`src/`) | via advise |
| `cc_step_a64_ctrl` | (c) | 0 | — | 1,024 | +1,024 | deferred (stub PROVEN) | via advise |
| `cc_step_a64_mem` | (d) | 9 (var shift) | — | 2,952 | +2,952 | deferred (stub PROVEN) | via advise |
| `cc_step_a64_gen` | (d) | 5 (var shift) | — | 940 | +940 | deferred (stub PROVEN) | via advise |
| `cc_step_x86_ctrl` | (c) | 0 | — | 900 | +900 | deferred (stub PROVEN) | via advise |
| `cc_step_x86_mem` | (d) | 2 (var shift) | — | 1,904 | +1,904 | deferred (stub PROVEN) | via advise |
| `cc_step_x86_gen` | (d) | 1 (var shift) | — | 1,072 | +1,072 | deferred (stub PROVEN) | via advise |
| `cc_try_jumptable` | (c) | 0 | — | 816 | +816 | deferred (stub PROVEN) | via advise |
| `cc_eval_and_report` | (c) | 0 | — | 1,564 | +1,564 | deferred (stub PROVEN) | via advise |
| `check_contracts` | (c) | 0 | 11,360† | 1,504 | -9,856 (+2,128 net†) | deferred (stub PROVEN) | via advise |
| **Total (`module advise_contracts` incl. 2,099 B tables)** | | **23 `if_arch` (22 shift + 1 temp), 0 `if_abi`** | **18,519** | **21,583** | **+3,064** | **26/39 in `src/`, 39/39 both ABIs** | **47** |

*†Net delta for `check_contracts` + its 12 split helpers is `11,360 B → 13,488 B` (`+2,128 B`).*

## WP20a Results (`src/advise.asm` + `src/advise_rules.asm` + `src/advise_intent.asm`)

**Baseline (commit `3b01322`, pre-WP20a):**
- `./sapphire` (`--target aapcs64`): **512,720 bytes**
- Module sizes: `advise` = **12,606 B**, `advise_rules` = **12,299 B**, `advise_intent` = **10,038 B** (**34,943 B** combined)

**Post-WP20a (stage-1 from C17 seed; stage-2 self-host blocked on `src/core.asm:4` `SYM_MAX = 32768`, see below):**
- `sapphire.s1` (`--target aapcs64`): **518,344 bytes** (**+5,624 B / +1.10%**; matches combined module delta `34,943 B → 40,567 B` to the exact byte, 0 B external caller delta)
  - `module advise` (41 routines): `12,606 B → 14,906 B` (**+2,300 B**)
  - `module advise_rules` (12 routines): `12,299 B → 14,259 B` (**+1,960 B**)
  - `module advise_intent` (10 routines): `10,038 B → 11,402 B` (**+1,364 B**)
- **Interface decisions (0 edits to `src/advise_contracts.asm` or any other file outside WP20a):**
  - **`advise.push_finding_rec(ac @ abi.arg0, rec @ abi.arg1)`:** new portable 2-arg routine taking a pointer to a caller-owned 64-byte `AdviseFinding` (`FD_RULE..FD_CS`) in `frame locals(...)`. Updated all 20 call sites in `src/advise.asm` (2), `src/advise_rules.asm` (11), and `src/advise_intent.asm` (7).
  - **`advise.push_finding` (9-arg compatibility shim):** retained as a portable 0-stack leaf with 1 `if_arch` arm reading `x6/x7/[sp]` (AArch64) or `[rsp+8..24]` (x86-64) so `src/advise_contracts.asm`'s 5 callers (lines 1402, 1427, 1513, 4682, 4748) work unchanged until WP20b reconciliation.
  - **`advise_intent.a64_extract_base_bump` (3-reg return):** mapped `(ok, base_num, delta)` to pairwise-distinct `(abi.ret0, abi.arg1, abi.arg2)` with `assert_distinct`.
  - **Removed cross-module data dependency on `advise_contracts.xm_ptest`:** replaced with local `d_f_ptest: byte "ptest", 0` in `src/advise.asm`.
- **Native arms (2 `if_arch` sites total, 0 `if_abi` sites across all 63 routines):**
  - `advise.sb_u64`: 1 `if_arch` arm (`udiv`/`msub` vs `div` by 10).
  - `advise.push_finding`: 1 temporary `if_arch` arm (compatibility shim for WP20b's 5 callers; removable once WP20b switches to `push_finding_rec`).
  - All other 61 routines (including all 12 in `src/advise_rules.asm` and all 10 in `src/advise_intent.asm`) have **0 `if_arch` arms and 0 `if_abi` arms** (100% pure `do portable`; bit-mask lookups use `d_bit32_tbl`, lane shifts use constant `<<= 16`, `sdiv` by 4/8 uses `>>>= 2/3`).
- **Contracts:**
  - **51/63** self-contained routines contracted directly in `src/` (`38` in `advise.asm`, `8` in `advise_rules.asm`, `5` in `advise_intent.asm`), bringing `src/sapphire.asm` from **388 → 439/439 PROVEN** (0 violated, 0 unproven, 0 findings; `tests/test_selfhost.sh` updated to 439).
  - **12/63** deferred in `src/` (`eval_pure_i64`, `eval_pure_u32`, `run_advise`; `check_zero_branch`, `check_x86_proven_rules`, `check_address_arithmetic`, `check_constant_materialization`; `check_paired_memory`, `a64_extract_base_bump`, `check_indexed_memory`, `check_leaf_frame`, `check_vectorization`) due to uncontracted `expr.eval` / `advise_contracts.check_contracts`.
  - **63/63** WP20a routines (**119/119** total with stubs/sys) verified **PROVEN (0 violated, 0 unproven, 0 findings)** on both `--target aapcs64` and `--target sysv_x64` in `tests/difftest/test_wp20a_advise.sh` (registered in `tests/difftest/run.sh`).
- **Differential execution (`tests/difftest/specs/wp20a_*.spec`, 10 specs, 86 vectors):** all 86 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP20a AArch64 in `tests/difftest/ref/advise*_a64.asm`) modes.
- **Byte-identity verification (pre-WP20a `sapphire_base` vs post-WP20a `sapphire_s1`):**
  - 127/127 sampled advise invocations (pre-WP20a `src/sapphire.asm` `check --contracts` / `--intent` / `--intent --explain` / `--hide`, `tools/kdb/main.asm` `check --contracts` / `--intent` / `--intent --explain`, `std/`, `examples/`, and all portable fixtures) are **100% byte-identical**.
  - `tests/test_advise_callbacks.sh`: 29/29 PASS; `tests/kdb/test_advise_gate.sh`: 37/37 KDB entry points PASS.
- **Blocker requiring owner change outside WP20a scope:** `src/core.asm:4` has `SYM_MAX = 32768`. Pre-WP20a `src/sapphire.asm` already had 19,180 private labels (~31.7k total symbols), so converting `src/advise*.asm` to `do portable` exceeds `SYM_MAX = 32768` at stage 2 (`./sapphire.s1 build --target aapcs64 src/sapphire.asm` exits with `fatal: symbol table capacity exceeded`). Raising `SYM_MAX = 65536` (and `SYM_HT_CAP = 131072`, `SYM_HT_MASK = 131071`) in `src/core.asm:4-8` unblocks stage-2 self-hosting for WP20a, WP12, WP17, and WP20b.

## WP17 Results (`src/x86_simd.asm`)

**Baseline (commit `3b01322`, pre-WP17):**
- `./sapphire` (`--target aapcs64`): **512,720 bytes**
- `module x86_simd` (code + tables): **29,056 bytes** (22,264 B code + 6,788 B tables)
- `module x86_x87`: **8,208 bytes**

**Post-WP17 (stage-1 image built by `./bootstrap/sapphire` — see blocker note below on `src/core.asm:4` `SYM_MAX`):**
- `./sapphire` (`--target aapcs64`, stage-1): **521,304 bytes** (**+8,584 B / +1.67%**; `module x86_simd` `29,056 B → 37,600 B` = `+8,544 B`; `module x86_x87` `8,208 B → 8,248 B` = `+40 B`)
- **Fixed-input timing benchmark:** skipped per process change (owner directive; `src/x86_simd.asm` is not on the AArch64 self-compile hot path).
- **Interface & structural decisions (1 external caller edit in `src/x86_x87.asm`):**
  - **`x86_simd.apply_rm_op(args: ApplyRmArgs*)`** (`ARO_INSN..ARO_MSZ`, 56 B caller-owned parameter record replacing 7-arg `x0..x6`): embedded `ApplyRmArgs` at offset 0 of `XSimdEncCtx` (128 B) so all 33 internal call sites in `src/x86_simd.asm` only write 3 fields (`ARO_OP`, `ARO_RCLS`, `ARO_MSZ`) and pass `ctx*` directly in `abi.arg0`. Updated sole external caller `src/x86_x87.asm:emit_mem_x87` (`+40 B`), removing the temporary `if_arch aarch64 mov x6, 0` arm (both `src/x86_x87.asm` and `src/x86_simd.asm` now have **0 `if_arch` arms**).
  - **Modularization:** Split monolithic 3,750-line `try_encode` into 11 cohesive category helpers (`enc_0op_1op`, `enc_vex_fma_bcast`, `enc_vex_perm_gather`, `enc_vex_extr_p4`, `enc_tbl_legacy`, `enc_tbl_vex`, `enc_tbl_simd`, `enc_packed_shifts`, `enc_conv_msk`, `enc_movdq`, `enc_pextr_pinsr_mmx`) sharing `XSimdEncCtx*`, and split 2,286-line `disasm_simd_op` into 6 category helpers (`disasm_simd_1op`, `disasm_simd_vex_m2`, `disasm_simd_vex_m3`, `disasm_simd_shifts_cvt`, `disasm_simd_msk_pextr`, `disasm_simd_tbl`) sharing `XSimdDisCtx*` (72 B) with a 3-way status (`0=next, 1=ok, 2=#UD fail`) preserving exact `#UD` rejections. Eliminated all dynamic `str/stp [sp, -N]!` pushes in favor of static `frame locals(...)` (`abi.s0..s4` only, reserving `abi.s5`/`r15` for `pin state`).
  - **Native arms:** **0 `if_arch` arms and 0 `if_abi` arms** across all 28 routines in `src/x86_simd.asm` (100% pure `do portable`). Rewrote all 72 `csel`/`cset` sites as structured `if … else … end`, replaced the sole variable shift (VSIB gather scale `1 << (sib >> 6)` for `1..3`) with a bounded portable `if/elseif`, and used `:=` for register-to-register copies.
- **Contracts:**
  - **15/28** self-contained routines in `src/x86_simd.asm` contracted unconditionally in `src/` (`set_vex`, `set_mand_pp`, `set_legacy_op`, `finish_cand`, `check_imm8`, `tbl_expect_msz`, `out_vreg`, `out_mm`, `disasm_simd_1op`, `disasm_simd_vex_m2`, `disasm_simd_vex_m3`, `disasm_simd_shifts_cvt`, `disasm_simd_msk_pextr`, `disasm_simd_tbl`, `disasm_simd_op`).
  - **Enabled 5 deferred WP15 sibling contracts:** `x86_x87.emit_fixed_x87` (1/3 in `src/x86_x87.asm`) and `x86_dis.{disasm_vex, disasm_0f, disasm_one, disasm_buffer}` (4/4 — **19/19** `src/x86_dis.asm` now contracted and PROVEN in `src/`!).
  - Brings `src/sapphire.asm` from **388 → 408/408 PROVEN** (0 violated, 0 unproven, 0 findings; `tests/test_selfhost.sh` updated to 408).
  - **Remaining deferred contracts:** 13 encoder routines in `src/x86_simd.asm` (`apply_rm_op`, `enc_*`, `try_encode`), 2 in `src/x86_x87.asm` (`emit_mem_x87`, `try_encode`), and `x86_enc.encode_stmt` remain blocked solely on `expr.eval` -> `x86_enc.resolve_mem` (WP12). All **28/28** `src/x86_simd.asm` routines and **24/24** WP15 routines are verified **PROVEN (0 violated, 0 unproven, 0 findings, seed == selfhost)** on both `aapcs64` and `sysv_x64` in `tests/difftest/test_wp17_x86_simd.sh` and `tests/difftest/test_wp15_contracts.sh`.
- **Differential execution:** 8 unit `.spec` files (`tests/difftest/specs/x86_simd_*.spec`, 39 vectors) + all 5 WP15 `x86_x87_*.spec` files pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved `tests/difftest/ref/x86_simd_a64.asm`) modes, plus `tests/difftest/test_wp17_x86_simd.sh` verifying **160 x86 SIMD/x87 instructions (6,271 B encoded + disassembled output)** byte-identically across `sysv_x64` NATIVE == `aapcs64` EMULATED == preserved AArch64 reference.
- **Full ISA audits & sampled byte-identity:**
  - `bash tests/test_isa_x86_simd.sh --full`: **0 failures** (8,264/8,264 positive encode/disasm/text/round-trip, 92/92 negative, 20,638 decode sweep probes, 180,104 diff acceptance cases).
  - `bash tests/test_isa_x86_gp.sh --full`: **0 failures** (4,077/4,077 valid, 148/148 invalid, 61,039 decode sweep probes, 73,688 diff acceptance cases).
  - `tools/kdb/main.asm` (`794,680 B`), `tests/fixtures/boot.asm` (`512 B`), `tests/spine/sapphire.asm` (`5,016 B`), and 3× 256 KiB random streams in 16/32/64-bit modes (`8.38 MiB` disassembled text) are 100% byte-identical old vs new; `tests/test_std_simd_x64.sh` passes native x86-64 SSE2/AVX2/FMA3 execution (`X64_STD_SIMD_OK`).
- **Blocker (outside WP17 ownership):** `src/core.asm:4` defines `SYM_MAX = 32768`. Adding WP17's 2,196 portable private `.L` labels pushes `src/sapphire.asm` past 32,768 total symbols (`fatal: symbol table capacity exceeded` during stage-2 self-compile; `./bootstrap/sapphire` has no fixed cap and assembles stage-1 cleanly). Raising `SYM_MAX` to `65536` (and `SYM_HT_CAP = 131072`, `SYM_HT_MASK = 131071`) in `src/core.asm` is required for `make sapphire` (`s1 == s2 == s3`) and WP12/WP20.

### Per-Routine AArch64 Byte Deltas (11 Original → 28 Routines: +8,536 B module total)

| Routine | Class | Native Arms | Base (B) | WP17 (B) | Delta (B) | Contract | Vectors |
|---|---|---|---:|---:|---:|---|---:|
| `x86_simd.set_vex` | (b) | none | 56 | 76 | +20 | PROVEN (`src/`) | 4 |
| `x86_simd.set_mand_pp` | (b) | none | 28 | 32 | +4 | PROVEN (`src/`) | 4 |
| `x86_simd.set_legacy_op` | (b) | none | 76 | 84 | +8 | PROVEN (`src/`) | 4 |
| `x86_simd.finish_cand` | (b) | none | 64 | 52 | -12 | PROVEN (`src/`) | 2 |
| `x86_simd.check_imm8` | (b) | none | 36 | 48 | +12 | PROVEN (`src/`) | 7 |
| `x86_simd.tbl_expect_msz` | (b) | none | 112 | 128 | +16 | PROVEN (`src/`) | 10 |
| `x86_simd.apply_rm_op` | (c) | none | 276 | 396 | +120 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_0op_1op` | (c) | none | — | 520 | +520 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_vex_fma_bcast` | (c) | none | — | 1,508 | +1,508 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_vex_perm_gather` | (c) | none | — | 2,680 | +2,680 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_vex_extr_p4` | (c) | none | — | 2,088 | +2,088 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_tbl_legacy` | (c) | none | — | 1,264 | +1,264 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_tbl_vex` | (c) | none | — | 2,220 | +2,220 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_tbl_simd` | (c) | none | — | 600 | +600 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_packed_shifts` | (c) | none | — | 1,172 | +1,172 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_conv_msk` | (c) | none | — | 1,548 | +1,548 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_movdq` | (c) | none | — | 1,804 | +1,804 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.enc_pextr_pinsr_mmx` | (c) | none | — | 2,380 | +2,380 | deferred (stub PROVEN) | via 157 corpus |
| `x86_simd.try_encode` | (c) | none | 13,468† | 288 | -13,180 (+4,604 net†) | deferred (stub PROVEN) | 157 corpus |
| `x86_simd.out_vreg` | (b) | none | 60 | 52 | -8 | PROVEN (`src/`) | 4 |
| `x86_simd.out_mm` | (b) | none | 40 | 36 | -4 | PROVEN (`src/`) | 4 |
| `x86_simd.disasm_simd_1op` | (c) | none | — | 920 | +920 | PROVEN (`src/`) | via 157 corpus |
| `x86_simd.disasm_simd_vex_m2` | (c) | none | — | 2,896 | +2,896 | PROVEN (`src/`) | via 157 corpus |
| `x86_simd.disasm_simd_vex_m3` | (c) | none | — | 1,516 | +1,516 | PROVEN (`src/`) | via 157 corpus |
| `x86_simd.disasm_simd_shifts_cvt` | (c) | none | — | 1,900 | +1,900 | PROVEN (`src/`) | via 157 corpus |
| `x86_simd.disasm_simd_msk_pextr` | (c) | none | — | 2,572 | +2,572 | PROVEN (`src/`) | via 157 corpus |
| `x86_simd.disasm_simd_tbl` | (c) | none | — | 1,824 | +1,824 | PROVEN (`src/`) | via 157 corpus |
| `x86_simd.disasm_simd_op` | (c) | none | 8,048† | 200 | -7,848 (+3,780 net†) | PROVEN (`src/`) | 157 corpus + 768 KiB |
| **Total (`module x86_simd`)** | | **0 `if_arch` + 0 `if_abi`** | **29,056** | **37,592** | **+8,536** | **15/28 in `src/`, 28/28 both ABIs (+5 sibling)** | **39 (+157)** |

*†Net deltas include all split category helpers (`try_encode` + 11 helpers: `13,468 B → 18,072 B` = `+4,604 B`; `disasm_simd_op` + 6 helpers: `8,048 B → 11,828 B` = `+3,780 B`). Data tables (`t_pp_pfx..simd_tbl` = 6,788 B) are verbatim unchanged.*

---

## WP13 Results (`src/ext.asm`)

**Baseline (commit `c8e3986`, pre-WP13):**
- `./sapphire` (`--target aapcs64`): **532,376 bytes** (`module ext`: **34,900 B**, `module core`: **23,344 B**)

**Post-WP13:**
- `./sapphire` (`--target aapcs64`, fixed point `s1 == s2 == s3` + stage-0 seed parity): **535,424 bytes** (**+3,048 B / +0.57%**)
  - `module ext` (88 routines + tables, replacing `ext_emit_alu_ri_have_expr` fall-through with standalone `ext_emit_alu_re` / `ext_emit_alu_ri`): `34,900 B` → `37,916 B` (**+3,016 B**)
  - `module core` (removed temporary `outargs 8` + `if_arch` arm for `ext.parse_do_block`): `23,344 B` → `23,372 B` (**+28 B**)
  - Alignment delta: **+4 B**
- **Native arms:** **0 `if_arch` arms and 0 `if_abi` arms** across all 88 routines in `src/ext.asm` (100% pure `do portable`). Rewrote `ext_fmt_phys_reg`'s `udiv`/`msub` by 10 (for AArch64 `x0..x30`) as a bounded portable subtraction loop, rewrote all `csel`/`cset` sites as structured `if … else … end`, and used `:=` (static-binding-elided copy) everywhere.
- **Interface & parameter-record changes (1 external caller edit in `src/core.asm`):**
  - `ext.parse_do_block(ParseDoArgs*)` (`PDOA_*`, 56 B): replaced 7-arg signature (`x0..x6`), removing WP11's temporary `outargs 8` and `if_arch` arm in `src/core.asm:parse_file_tokens` (and updated WP11 stub fixtures).
  - Unified `ExtMemArgs` (64 B, `EMA_*`) for `ext_parse_mem_access(ctx, line, ExtMemArgs*) -> ok` (replacing 6-register return `x0..x5`), `ext_emit_load(ExtMemArgs*)`, `ext_emit_store(ExtMemArgs*)`, `ext_xop_mem(X86Op*, ExtMemArgs*)`, and `ext_aop_mem(A64Op*, ExtMemArgs*)` (all module-private).
  - `PortCheckArgs` (56 B, `PCA_*`) for `ext_record_port_check(PortCheckArgs*)` and `RecordMatchArmArgs` (56 B, `RMAA_*`) for `ext_record_match_arm(RecordMatchArmArgs*)` (both module-private).
  - All 20+ `s>5` routines reduced to `abi.s0..s4` + static `frame locals(...)` (0 dynamic `str/stp [sp, -16]!` pushes; `abi.s5`/`r15` reserved for `pin state`).
  - Promoted `ext_emit_one_note`'s 4 inline string literals to module-level `ext_s_eon_*` labels.
- **Contracts (`src/sapphire.asm`: 574 → 690/690 PROVEN on this branch, +116 contracts, 0 violated, 0 unproven, 0 findings, seed == selfhost byte-for-byte):**
  - `src/ext.asm`: **88/88** (100%) unconditionally contracted and PROVEN directly in `src/`, plus verified on both `--target aapcs64` and `--target sysv_x64` via the new `wp13` entry in `tests/difftest/wp_contracts.json`.
  - Enabled **28** newly-provable deferred contracts across 7 sibling files:
    - `src/core_abi.asm` (+2: `parse_dll_import`, `parse_pin_decl` → **17/17**, 100%)
    - `src/core_decl.asm` (+1: `parse_struct_decl` → **27/27**, 100%)
    - `src/core.asm` (+4: `parse_include`, `parse_include_ex`, `pft_dir_inc_imp`, `parse_file_tokens` → **54/54**, 100%)
    - `src/x86_x87.asm` (+2: `emit_mem_x87`, `try_encode` → **5/5**, 100%)
    - `src/x86_simd.asm` (+13: `apply_rm_op`, 11 `enc_*`, `try_encode` → **28/28**, 100%)
    - `src/x86_enc.asm` (+1: `encode_stmt` → **29/29**, 100%)
    - `src/core_emit.asm` (+5: `assemble_file`, `layout_and_emit_obj`, `we_emit_one_stmt`, `write_expand_stdout`, `write_list_file` → **16/16**, 100%)
  - `core_emit.assemble_file` and `ext.write_expand_with_notes` are now both PROVEN, unblocking `sapphire.host_main` upon merge with WP20c.
- **Differential execution (`tests/difftest/specs/wp13_*.spec`, 9 specs, 96 vectors):** All 96 vectors pass both `portable` (`sysv_x64` NATIVE vs `aapcs64` EMULATED) and `reference` (`sysv_x64` portable vs preserved pre-WP13 `tests/difftest/ref/ext_a64.asm`) modes.
- **`--target sysv_x64` status:** **0 errors in `src/ext.asm`** (down from 1,808); only the 162 pre-WP20c CLI driver errors in `src/sapphire.asm` remain on this branch.

## WP20c Results (`src/sapphire.asm` CLI driver + final `advise` contract reconciliation)

- **Scope completed (`66d3cd4`, `c178fe7`):** Converted the CLI driver and option parsing in `src/sapphire.asm` (subsequently refactored into the clean-cut `build`/`check`/`advise`/`disasm`/`expand` CLI in `src/cli.asm`) to `do portable … end`.
- **Bridge removal & contracts:** Removed the temporary 9-argument `advise.push_finding` compatibility bridge (`src/advise.asm` / `src/advise_contracts.asm` now use `push_finding_rec` uniformly) and enabled the 27 remaining deferred `advise` contracts across `src/advise.asm`, `src/advise_contracts.asm`, `src/advise_rules.asm`, and `src/advise_intent.asm`.
- **Verification:** Added CLI option-parsing difftests and CLI-behavior vectors to the identity corpus (`tools/identity_corpus.json`), and raised `SYM_MAX` in `src/core.asm` to `65536` (resolving the temporary stage-2 symbol-table ceiling noted in WP17/WP20a).

## Finish line: native self-hosting on x86-64 and AArch64

With WP13 and WP20c merged, every routine in `src/` and the imported `std/gpu` lowerers is portable assembly, and `src/sapphire.asm` assembles under both `--target aapcs64` and `--target sysv_x64`.

- `make` now selects `HOST_ABI` from `uname -m` (`x86_64` → `sysv_x64`, `aarch64`/`arm64` → `aapcs64`; override with `HOST_ABI=…`), so `./sapphire` is a native binary for the build host. No emulation is needed to build or run the toolchain.
- `tests/test_selfhost.sh` §1 checks the fixed point `s1 == s2 == s3` for every profile the host can execute (x86-64 natively, AArch64 natively or through qemu-user binfmt) and, when both run, that the x86-64-hosted and AArch64-hosted toolchains build byte-identical images for both targets. The C17 seed (`bootstrap/sapphire`) produces the same images at stage 0.
- Measured on the x86-64 development host: native self-compile 0.31 s versus 0.74 s for the AArch64 image under qemu; `make check-full` 115 s versus 170 s.
- Contracts proven by `advise --contracts` on `src/sapphire.asm`: **720/720 PROVEN** (up from 717 at WP20c merge after subsequent helper contracts), with 0 violated and 0 unproven.
