# `tools/defogger/arch/gpu/` — Native GPU ISA Structured Decoders & Formatters

Freestanding, pure Sapphire x86-64 assembly libraries for 100% offline GPU shader binary decoding and disassembly:

- **AMD RDNA2 (GFX10.3: `gfx1030`/`gfx1032`/`gfx1036`) & RDNA3 (GFX11: `gfx1100`)** — `rdna/`
- **Adreno A7xx `ir3`** — `ir3/`
- **SPIR-V 1.x** — `spirv/`
- **Unified `gpu disas` API** — `api.asm`

All modules follow the `tools/defogger/arch/x86/` and `tools/defogger/arch/a64/` invariants:
- **Zero OS calls, zero libc, zero heap allocation** — caller supplies all structs and output buffers.
- **Zero-byte import guarantee** — importing any module advances `$` by 0 bytes; code and tables are emitted only via explicit `emit`.
- **100% contract-verified** — every exported and internal routine carries a `contract` block proven by `sapphire advise --arch x86 --abi sysv_x64 --strict --contracts` with zero findings.
- **Unknown stays unknown** — unallocated, truncated, malformed, and bad-context inputs return distinct status codes and never guess.

## Unified `gpu disas` CLI Wiring API (`tools/defogger/arch/gpu/api.asm`)

Unified single-instruction dispatch across RDNA2/RDNA3/ir3/SPIR-V is exposed via `tools/defogger/arch/gpu/api.asm` (RDNA2/3 decoders are also wired directly into `tools/defogger/main.asm`, `target/kfd/`, and `ui/` for live wave disassembly):

```asm
import "tools/defogger/arch/gpu/api.asm" as gapi
```

### `gpu_disas_one` (for RDNA2, RDNA3, Adreno ir3)

```asm
contract gpu_disas_one
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 528
    stack_net 0
end
```

- **Inputs**:
  - `rdi` = `GpuDisasCtx*` (32 bytes): `{ bytes: u64, avail: u64, address: u64, isa: u32 (GPU_ISA_*), flags: u32 }`
  - `rsi` = `out_buf*` (nullable if only structured `GpuDisasMeta` is needed)
  - `rdx` = `out_cap`
  - `rcx` = `GpuDisasMeta*` (32 bytes, nullable): receives `{ status, length, cf_class, mem_class, mem_rw, wait_counters, text_len, branch_target, raw0, extra }`
- **Outputs**: `rax` = status (`0 = OK`, `1 = TRUNCATED`, `2 = UNKNOWN`, `3 = INVALID`, `4 = BAD_CTX`).

For SPIR-V modules (which have a 5-word header and module-level ID/name/line state), use the streaming API in `tools/defogger/arch/gpu/spirv/`:
1. `spv_parse_header(bytes, byte_len, SpvModule*) -> status`
2. Optional `spv_index_module(SpvModule*, SpvSymTab*, SpvIdMeta*, max_entries) -> status`
3. `spv_format_header(SpvModule*, out_buf, out_cap) -> len`
4. Loop `spv_next_insn(SpvModule*, SpvInsn*)` until `SPV_EOF (6)`, calling `spv_format_insn(SpvInsn*, SpvSymTab*(nullable), out_buf, out_cap) -> len`.

## Sub-Architectures

### 1. AMD RDNA2 & RDNA3 (`tools/defogger/arch/gpu/rdna/`)

- **Encodings**: `SOP1`, `SOP2`, `SOPK`, `SOPC`, `SOPP`, `SMEM`, `VOP1`, `VOP2`, `VOPC`, `VOP3`, `VOP3P`, `VOP3SD`, `VOPD` (GFX11), `DPP8`, `DPP16`, `SDWA` (GFX10), `VINTRP` (GFX10), `VINTERP` (GFX11), `LDSDIR` (GFX11), `DS`, `FLAT`, `GLOBAL`, `SCRATCH`, `MUBUF`, `MTBUF`, `MIMG` (with NSA), `EXP`.
- **Operands & Modifiers**: 32-bit literals (`0xFF`, mandatory literals for `fmamk`/`fmaak`/`s_setreg_imm32`), inline integer (`0..64`, `-1..-16`) and FP (`±0.5`, `±1.0`, `±2.0`, `±4.0`, `1/(2*pi)`) constants, SGPR/VGPR/VCC/EXEC/M0/TTMP/NULL/special classes (with GFX10 `0x7C=m0, 0x7D=null` vs GFX11 `0x7C=null, 0x7D=m0` swap), Wave32 vs Wave64 (`RDNA_FLAG_WAVE64`).
- **Control-Flow & Waitcnt Analysis**:
  - `cf_class`: `RCF_BRANCH`, `RCF_CBRANCH`, `RCF_SETPC`, `RCF_SWAPPC`, `RCF_CALL`, `RCF_ENDPGM`, `RCF_TRAP`, `RCF_BARRIER`, `RCF_WAITCNT`, `RCF_SENDMSG`, with resolved `branch_target = address + 4 + sext16(simm16) * 4`.
  - `mem_class`, `mem_rw`, `wait_counters` (`RCNT_VM`, `RCNT_LGKM`, `RCNT_EXP`, `RCNT_VS`), plus decoded `wait_vm`/`wait_lgkm`/`wait_exp`/`wait_vs` thresholds for both GFX10 and GFX11 `s_waitcnt` bitfields and `s_waitcnt_vscnt`.
- **Oracle**: `llvm-objdump --triple=amdgcn --mcpu=gfx1030|gfx1032|gfx1036|gfx1100 -d` and `llvm-mc`.
  - 100.00% length, 100.00% mnemonic, and 100.00% exact text match across all Sapphire offline-compiled compute/fragment shaders (`gfx1030`, `gfx1032`, `gfx1100`) and all `llvm-mc` per-encoding corpora (`gfx1030`, `gfx1100`) — including SDWA, MTBUF `format:[BUF_FMT_*]`, DPP8/16, VOPD, VINTERP, LDSDIR, and GFX11 True16 `.l`/`.h` suffixes.
  - 5k/50k/1M random sweeps per target (`gfx1030`, `gfx1032`, `gfx1036`, `gfx1100`): **0 FP (0.0000%), 0 FN (0.0000%), 100.0000% length, 100.0000% mnemonic, 100.0000% ISA exact text** (99.87–99.92% raw text vs `llvm-objdump`, with the remaining ~0.08–0.12% pinned and proven to be LLVM's `AMDGPUDisassembler::convertMIMGInst` silent fallback to un-converted TableGen base opcodes on architecturally invalid MIMG combinations such as `gather4 + tfe + d16`, `sample/gather4/mip + MSAA`, `gather4 + 1D/3D`, `NSA` size mismatch, or `VGPR > 255` overflow).
  - Opt-in large random sweeps: `GPUISA_SWEEP_1M=1 bash tests/defogger/test_gpuisa.sh` (1M words/target) or `GPUISA_SWEEP_10M=1` (10M words/target).

### 2. Adreno A7xx `ir3` (`tools/defogger/arch/gpu/ir3/`)

- **Categories 0–7**: Cat 0 (flow: `nop`, `br`, `jump`, `call`, `ret`, `kill`, `end`, etc.), Cat 1 (`mov`, `cov`, `mova`, `swz`, `movs`), Cat 2 (ALU2 + `bary.f`), Cat 3 (ALU3: `mad.*`, `sel.*`, `sad.*`, `fma.*`, `dp*`), Cat 4 (SFU: `rcp`, `rsq`, `log2`, `exp2`, `sin`, `cos`, `sqrt`), Cat 5 (TEX: `sam`, `isam`, `gather4*`, `dsx`/`dsy`, etc.), Cat 6 (MEM: `ldg`/`ldl`/`ldp`, `stg`/`stl`/`stp`, `atomic.*`, `ldc`), Cat 7 (`bar`/`fence`/`sleep`/`dc*`).
- **Flags & Register Files**: `(sy)`, `(ss)`, `(jp)`, `(rptN)`, `(sat)`, `(ei)`, `(even)`/`(pos_infinity)`/`(neg_infinity)`, `(neg)`, `(abs)`, `!` invert; `r`/`hr` (full/half GPR), `c`/`hc` (full/half const), `p0.x..w` (predicate), `a0.x`/`a1.x` (address), relative `r<a0.x+N>`/`c<a0.x+N>`.
- **Oracle & Opt-in Reproduction (`IR3_DISASM`)**:
  - Verified against Mesa's standalone freedreno `ir3-disasm` binary (defaults to Adreno A7xx / `gpu_id=700`): **144/144 (100.00%) exact text match** on Sapphire-compiled `adreno_a7xx` compute (112/112) and fragment (32/32) shaders, and **0 FP / 0 FN (100.000% classification agreement)** on 50,000 random 64-bit words via the embedded 232-entry A7xx `(mask & ~dontcare, match)` bitset table.
  - To rebuild Mesa's standalone `ir3-disasm` without `sudo` and re-run the live oracle check:
    ```bash
    python3 -m venv .ir3-oracle-venv
    .ir3-oracle-venv/bin/pip install meson ninja mako packaging pyyaml
    git clone --depth 1 https://gitlab.freedesktop.org/mesa/mesa.git .ir3-oracle-mesa
    PATH="$PWD/.ir3-oracle-venv/bin:$PATH" meson setup .ir3-oracle-build .ir3-oracle-mesa \
      -Dgallium-drivers=freedreno -Dvulkan-drivers= -Dtools=freedreno \
      -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled \
      -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Dllvm=disabled \
      -Dshader-cache=disabled -Dbuild-tests=false -Dxmlconfig=disabled -Dzstd=disabled
    PATH="$PWD/.ir3-oracle-venv/bin:$PATH" ninja -C .ir3-oracle-build -j4 src/freedreno/isa/ir3-disasm
    IR3_DISASM="$PWD/.ir3-oracle-build/src/freedreno/isa/ir3-disasm" bash tests/defogger/test_gpuisa.sh
    rm -rf .ir3-oracle-venv .ir3-oracle-mesa .ir3-oracle-build
    ```

### 3. SPIR-V 1.x (`tools/defogger/arch/gpu/spirv/`)

- **Parser & Indexer**: Header validation (magic `0x07230203`, alignment, truncation, bound, schema), word-count & ID-bound checks, active `OpLine`/`OpNoLine`/`NonSemantic.Shader.DebugInfo.100` `DebugLine` tracking, single-pass `spv_index_module` for `OpName`/`OpString`, `OpType*`, `OpDecorate`/`OpMemberDecorate`.
- **Formatter**: `spirv-dis` compatible header and instruction formatting (`SPV_SYNTAX_RAW_ID` matching `spirv-dis --raw-id`, plus optional `SpvSymTab` debug-name resolution).
- **Oracle**: Installed Khronos `spirv-dis` (SPIRV-Tools).
