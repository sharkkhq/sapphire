# x86 General-Purpose (16/32/64-bit) ISA Coverage Ledger

- **Audit harness:** `tools/isa_audit/x86_gp.py` + `tools/isa_audit/x86_accept.py`
  - `--quick` (default `make test-isa-x86-gp`, ~31 s): **3,511 valid forms** (encode + disasm text-parity + round-trip), **148 invalid forms** (all rejected), **5,108 decode-sweep probes**, and **24,508 differential operand-acceptance perturbations** across 16/32/64-bit modes.
  - `--full` (~65 s): **4,077 valid forms**, **148 invalid forms**, **61,039 decode-sweep probes**, and **73,688 differential operand-acceptance perturbations** across 16/32/64-bit modes.
- **Runner / Makefile target:** `tests/test_isa_x86_gp.sh` / `make test-isa-x86-gp`
- **Sources audited:** `src/x86_enc.asm`, `src/x86_dis.asm` (merged on `main` in `4a6665e`; differential operand-acceptance audit added in `44a6a06`).
- **Oracles:** `llvm-mc` (LLVM 23.1.3; `-triple=x86_64`, `-triple=i386`, `-triple=i386-unknown-unknown-code16`, `-x86-asm-syntax=intel -output-asm-variant=1`) and GNU `as` + `objdump -D -b binary -M intel`, adjudicated against Intel SDM Vol. 2 / AMD APM where oracles disagree.

---

## Per-Mnemonic Coverage Matrix

| Category | Mnemonic(s) | Forms Tested | Widths | CPU Modes | Status |
|---|---|---|---|---|---|
| ALU Group 1 | `add`, `or`, `adc`, `sbb`, `and`, `sub`, `xor`, `cmp` | `r,r`, `r,m`, `m,r`, `r,imm8`, `r,imm`, `acc,imm`, `m,imm8`, `m,imm`; `0x82` 16/32-bit alias in dis; AH–DH, SPL–DIL, R8B–R15B, R8–R15 | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `0x82` dis) |
| Unary | `not`, `neg`, `inc`, `dec` | `r`, `m`; 16/32-bit short `40+r`/`48+r` vs 64-bit `FF /0..1` | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `LOCK` dis check on `40..4F`) |
| Test | `test` | `r,r`, `m,r`, `r,m`, `acc,imm`, `r,imm`, `m,imm` | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| Mul/Div | `mul`, `div`, `idiv`, `imul` | 1-op `r`/`m` (8/16/32/64); 2-op `imul r,r/m`, `imul r,imm`; 3-op `imul r,r/m,imm8/16/32` | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `LOCK` dis rejection on `F6/F7 /4..7`) |
| Shifts & Rotates | `rol`, `ror`, `rcl`, `rcr`, `shl`, `sal`, `shr`, `sar` | `r,1`, `r,cl`, `r,imm8`, `m,1`, `m,cl`, `m,imm8` | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `LOCK` dis rejection) |
| Double Shifts | `shld`, `shrd` | `r,r,imm8`, `r,r,cl`, `m,r,imm8`, `m,r,cl` | 16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| Bit Ops | `bt`, `bts`, `btr`, `btc` | `r,r`, `m,r`, `r,imm8`, `m,imm8` | 16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| Bit Scan/Count | `bsf`, `bsr`, `popcnt`, `lzcnt`, `tzcnt` | `r,r`, `r,m` | 16/32/64 | 16/32/64 | **fixed** (round-2 reject invalid `F2 0F BC/BD` in dis) |
| BMI1 / BMI2 | `andn`, `bextr`, `blsi`, `blsmsk`, `blsr`, `bzhi`, `mulx`, `pdep`, `pext`, `rorx`, `sarx`, `shlx`, `shrx` | All VEX.LZ.0F38/0F3A reg/mem/imm8 forms | 32/64 | 32/64 | **fixed** (round-2 encoder + VEX disassembler) |
| ADX | `adcx`, `adox` | `r, r`, `r, m` (`66/F3 0F 38 F6 /r`) | 32/64 | 32/64 | **fixed** (round-2 encoder + disassembler) |
| MOV & MOFFS | `mov`, `movabs` | `r,r`, `r,m`, `m,r`, `r,imm`, `m,imm`, `movabs r64,imm64`, `moffs` `A0`–`A3` (16/32-bit canonical + 64-bit `movabs` moffs64 + seg/addr overrides), `sreg`/`cr`/`dr` moves | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `A0`–`A3` moffs, `48 8E` REX.W dis, `LOCK` rejection on `B0..BF`) |
| Extend Moves | `movzx`, `movsx`, `movsxd` | `r16/32/64, r/m8`, `r32/64, r/m16`, `movsxd r64, r/m32` | 8/16/32/64 | 16/32/64 | **fixed** (round-2 `movsxd` explicit `dword` hint in dis) |
| LEA | `lea` | `r16/32/64, [mem]` incl. SIB, disp8/32, `[rip+disp]` | 16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 reject illegal `mod==3` in dis) |
| Atomic / Swap | `xchg`, `cmpxchg`, `xadd`, `cmpxchg8b`, `cmpxchg16b`, `bswap` | `xchg r,r` (incl. `90+r`), `r,m`, `m,r`; `cmpxchg`/`xadd r/m,r`; `cmpxchg8b m64`; `cmpxchg16b m128`; `bswap r32/64` | 8/16/32/64/128 | 16/32/64 | **fixed** (`a27108a` + round-2 `bswap` 16-bit osize in dis) |
| Conditionals | `cmovcc`, `setcc`, `jcc` (all 16 CCs + all 30 aliases) | `cmovcc r,r/m` (16/32/64); `setcc r/m8`; `jcc` short `rel8` & near `rel16`/`rel32` | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `setcc` `byte` hint & `66 0F 8x` rel16/32 length in dis) |
| Control Flow | `jmp`, `call`, `ljmp`, `lcall`, `ret`, `retn`, `retf`, `retfq` | direct rel8/16/32, indirect `r`/`m`, far `seg:off` (16/32), far indirect `m16:*`, `ret/retf/retfq imm16` | 16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `66 E8/E9` rel16/32 length & `48 CA` `retfq` in dis) |
| Loops & Frame | `loop`, `loope`/`loopz`, `loopne`/`loopnz`, `jcxz`, `jecxz`, `jrcxz`, `enter`, `leave` | `rel8` (incl. `0x67` per mode); `enter imm16, imm8`; `leave` | 16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| Interrupts | `int`, `int3`, `int1`/`icebp`, `into`, `iret`, `iretw`, `iretd`, `iretq` | `int imm8`, zero-op forms | 16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| Stack & Flags | `push`, `pop`, `pushf`/`popf`, `pushfw`/`popfw`, `pushfd`/`popfd`, `pushfq`/`popfq`, `lahf`, `sahf` | GP reg (mode-checked), mem (`FF /6`, `8F /0`), `push imm8/16/32` (`6A`/`68`), segment regs (`es..gs`, mode-checked) | 16/32/64 | 16/32/64 | **fixed** (`a27108a` + round-2 `LOCK` dis rejection on `50..5F` & sreg push/pop) |
| Legacy 16/32-bit & Far Loads | `aaa`, `aas`, `daa`, `das`, `salc`, `aam` (0/1-op), `aad` (0/1-op), `pusha`/`popa`/`pushaw`/`popaw`/`pushad`/`popad`, `bound`, `arpl`, `lds`, `les`, `lfs`, `lgs`, `lss`, `xlat`/`xlatb` | 16/32-bit-only ops rejected in 64-bit; `lfs`/`lgs`/`lss`/`xlatb` all modes; `mod!=3` enforced on mem-only ops in dis | 16/32/64 | 16/32/64 | **fixed** (round-2 encoder + disassembler + 64-bit rejection) |
| String Ops | `movs*`, `stos*`, `lods*`, `cmps*`, `scas*`, `ins*`, `outs*` + `rep`/`repe`/`repne` | all widths `b`/`w`/`d`/`q` (64-bit for `q`) | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| I/O | `in`, `out` | `al/ax/eax, imm8|dx` and `imm8|dx, al/ax/eax` | 8/16/32 | 16/32/64 | **pass** |
| Sign-Extend | `cbw`, `cwde`, `cdqe`, `cwd`, `cdq`, `cqo` | zero-op | 16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| System / Misc | `nop` (`90` & `0F 1F /0`), `pause`, `hlt`, `cli`, `sti`, `cld`, `std`, `clc`, `stc`, `cmc`, `cpuid`, `rdtsc`, `rdtscp`, `rdmsr`, `wrmsr`, `rdpmc`, `wbinvd`, `wbnoinvd`, `invd`, `clts`, `swapgs`, `syscall`, `sysret`/`q`, `sysenter`, `sysexit`/`q`, `xgetbv`, `xsetbv`, `ud2`, `ud1`, `ud0`, `lfence`, `mfence`, `sfence`, `sgdt`, `sidt`, `lgdt`, `lidt`, `invlpg`, `sldt`, `str`, `lldt`, `ltr`, `verr`, `verw`, `lar`, `lsl`, `smsw`, `lmsw`, `rdfsbase`, `rdgsbase`, `wrfsbase`, `wrgsbase`, `rdrand`, `rdseed`, `rdpid`, `movbe`, `crc32`, `clflush`, `clflushopt`, `clwb`, `monitor`, `mwait`, `clac`, `stac`, `endbr64`, `endbr32`, `invpcid`, `rdpkru`, `wrpkru`, `rsm`, `serialize`, `movdiri`, `movdir64b`, `enqcmd`, `enqcmds`, `umonitor`, `umwait`, `tpause`, `getsec`, `invlpgb`, `tlbsync`, `rdpru`, `mcommit`, `clzero`, `monitorx`, `mwaitx`, `hreset` | zero-op, 1-op reg/mem/imm8, 2-op reg/mem; `mod!=3` enforced on mem-only ops | 8/16/32/64 | 16/32/64 | **fixed** (`a27108a` + `161e8a6` + round-3 additions) |
| Hypervisor (VMX & SVM) | `vmxon`, `vmxoff`, `vmclear`, `vmptrld`, `vmptrst`, `vmread`, `vmwrite`, `vmlaunch`, `vmresume`, `vmcall`, `vmfunc`, `invept`, `invvpid`, `vmrun`, `vmload`, `vmsave`, `vmmcall`, `stgi`, `clgi`, `skinit`, `invlpga` | zero-op, 1-op reg/mem, 2-op reg/mem (incl. SVM optional operand forms) | 16/32/64 | 16/32/64 | **fixed** (round-3 encoder + disassembler) |
| TSX & CET & UINTR | `xbegin`, `xend`, `xabort`, `xtest`; `incsspd`/`q`, `rdsspd`/`q`, `saveprevssp`, `rstorssp`, `wrssd`/`q`, `wrussd`/`q`, `setssbsy`, `clrssbsy`; `uiret`, `testui`, `clui`, `stui`, `senduipi` | rel16/rel32, imm8, 0/1/2-op reg/mem; 64-bit-only enforcement for CET `q` & UINTR | 16/32/64 | 16/32/64 | **fixed** (round-3 encoder + disassembler + mode validation) |
| Addressing Modes | `[base]`, `[base+disp8/32]`, `[base+idx*s+disp]`, `[idx*s+disp32]`, `rsp`/`r12` SIB, `rbp`/`r13` disp, `[rip+disp]`, `[abs disp32]`, `0x67` overrides, 16-bit ModRM table, `[seg:...]` | 33 modes in 64-bit, 21 in 32-bit, 18 in 16-bit | 16/32/64 | 16/32/64 | **fixed** (`a27108a`) |
| Prefixes | `lock`, `rep`/`repe`/`repne`, `es:`..`gs:`, `0x66`, `0x67` | legal lockable mem-dest ops + rejection of illegal `lock` | 16/32/64 | 16/32/64 | **fixed** (`a27108a` + `161e8a6`) |
| Negative / Invalid | 148 invalid forms across 10 categories | explicit non-zero exit + diagnostic | all | 16/32/64 | **rejected-as-invalid** (148/148) |

---

## Disassembly Text-Parity Normalization Rules

`tools/isa_audit/x86_gp.py` checks `sapphire disasm` output text directly against `llvm-mc --disassemble -output-asm-variant=1` (and GNU `objdump -M intel` during the decode sweep). Every normalization rule is explicit and justified:

1. **Syntax & formatting:** lowercase, collapse whitespace, strip `ptr` / `short` / `near`, normalize `xmmword` -> `oword` (Sapphire 128-bit memory keyword), normalize `seg:[expr]` <-> `[seg:expr]`, normalize `scale*idx` <-> `idx*scale`, drop redundant `*1` and `+ 0x0`, canonicalize hex/decimal and signed/unsigned immediate equivalence modulo operand width.
2. **Sapphire style rules (deliberate):**
   - Shift/rotate by 1: Sapphire emits explicit `, 1` (`rol dl, 1`, matching NASM/GAS/Intel SDM); LLVM omits `, 1`.
   - Zero-operand string ops: Sapphire emits `movsb`/`stosd`/etc.; LLVM emits explicit `es:[di], [si]` operands.
   - Far direct `jmp`/`call`: Sapphire emits `jmp 0x1234:0x5678`; LLVM emits `ljmp 4660, 22136`.
   - Far indirect `jmp far [mem]` / `call far [mem]`: Sapphire emits `far`; LLVM/objdump omit `far`.
   - RIP-relative `[rel 0xTARGET]`: Sapphire prints resolved target address (`PC + insn_len + disp`); normalized to `[rip +/- (TARGET - insn_len)]` so the exact numeric displacement is verified.
   - Commutative register order for `xchg r1, r2` and `test m, r` <-> `test r, m`.
   - Mode-default alias spellings (`retn`=`ret`, `sal`=`shl`, `xlat`=`xlatb`, `icebp`=`int1`, `repe`/`repz`=`rep`, `repnz`=`repne`, `pushal`=`pushad`, `sgdtw`/`sgdtd`=`sgdt`, `iretd`=`iret` in 32/64-bit, `aam 0xa`=`aam`, `movabs`=`mov`).
   - Redundant size keywords on memory operands when the other operand is a GP register (except `movzx`/`movsx`/`movsxd`/`crc32`, where memory size is strictly compared).
3. **Documented oracle quirks:**
   - LLVM 23 `i386-unknown-unknown-code16` decodes `98`/`99` as `cwde`/`cdq` instead of `cbw`/`cwd` (Intel SDM & `objdump -m i8086` confirm `cbw`/`cwd`).
   - LLVM prints `mov ds, eax` for `8E D8` and `lar eax, cx` / `lar rax, cx` for `0F 02`; Sapphire prints `mov ds, ax` and `lar eax, ecx` / `lar rax, rcx`.
   - GNU `objdump` prints `arpl ecx, eax` for `66 63 C1` (Intel SDM: `ARPL` is 16-bit only) and prints ignored prefix annotations (`data16`, `data32`, `addr16`, `addr32`, `rex.*`, `riz`/`eiz`, `ds:` in 64-bit).

---

## Decode Sweep Summary

- **`--quick` (5,108 probes across 16/32/64-bit):** `decoded_match=3,649`, `unk_invalid=733`, `unk_simd_x87=712`, `unk_deferred=14`, **`unk_missing_gp=0`**, **`mismatch=0`** (~14 s total including form audit).
- **`--full` (61,039 probes across 16/32/64-bit):** `decoded_match=52,979`, `unk_invalid=5,406`, `unk_simd_x87=2,503`, `unk_deferred=151`, **`unk_missing_gp=0`**, **`mismatch=0`** (~28 s total including form audit).

---

## Differential Operand-Acceptance Audit (`tools/isa_audit/x86_accept.py`)

Perturbs every valid form across 5 systematic classes (`imm_boundary`, `reg_swap`, `mem_size_swap`, `mem_addr_perturb`, `op_kind_swap`) in 16/32/64-bit modes and requires Sapphire to accept iff `llvm-mc` (cross-checked with GNU `as --fatal-warnings` and adjudicated per Intel SDM / documented Sapphire rules) accepts, with byte-identical output when both accept.

- **`--quick` (24,508 perturbations, 0 failed):**
  - `imm_boundary`: 13,734 total (`accepted_both=5,655`, `rejected_both=4,460`, `adjudicated=3,619`, `failed=0`)
  - `reg_swap`: 5,764 total (`accepted_both=1,178`, `rejected_both=4,564`, `adjudicated=22`, `failed=0`)
  - `mem_size_swap`: 2,433 total (`accepted_both=480`, `rejected_both=1,830`, `adjudicated=123`, `failed=0`)
  - `op_kind_swap`: 2,241 total (`accepted_both=474`, `rejected_both=1,737`, `adjudicated=30`, `failed=0`)
  - `mem_addr_perturb`: 336 total (`accepted_both=165`, `rejected_both=92`, `adjudicated=79`, `failed=0`)
  - Adjudication tags (3,873 total; zero parity-masking rules — every `kb != lb` where `lb == gb` fails): `imm_no_truncation=3603`, `llvm_mem_sz_quirk=77`, `disp_no_truncation_or_rip_idx=59`, `matches_gas_sdm=33`, `matches_gas_encoding=30`, `disp_no_truncation=12`, `explicit_mem_size_required=12`, `far_ind_sdm_encoding=10`, `mov_moffs64_requires_movabs=8`, `deferred_evex=7`, `direct_imm_target=6`, `deferred_tbm_bextr=4`, `jmp_call_64_size_sdm=4`, `waitpkg_r32_sdm=4`, `mov_cs_ud=3`, `untyped_mem_m_sdm=1`
- **`--full` (73,688 perturbations, 0 failed):**
  - `imm_boundary`: 15,306 total (`accepted_both=6,062`, `rejected_both=5,028`, `adjudicated=4,216`, `failed=0`)
  - `reg_swap`: 40,277 total (`accepted_both=3,619`, `rejected_both=36,533`, `adjudicated=125`, `failed=0`)
  - `mem_size_swap`: 9,332 total (`accepted_both=1,300`, `rejected_both=7,825`, `adjudicated=207`, `failed=0`)
  - `op_kind_swap`: 8,437 total (`accepted_both=1,973`, `rejected_both=6,294`, `adjudicated=170`, `failed=0`)
  - `mem_addr_perturb`: 336 total (`accepted_both=165`, `rejected_both=92`, `adjudicated=79`, `failed=0`)
  - Adjudication tags (4,797 total): `imm_no_truncation=4229`, `matches_gas_sdm=105`, `lock_reg_dst_ud=81`, `deferred_evex=80`, `llvm_mem_sz_quirk=78`, `matches_gas_encoding=74`, `disp_no_truncation_or_rip_idx=59`, `mov_cs_ud=24`, `disp_no_truncation=12`, `explicit_mem_size_required=12`, `far_ind_sdm_encoding=10`, `mov_moffs64_requires_movabs=8`, `deferred_tbm_bextr=7`, `direct_imm_target=6`, `jmp_call_64_size_sdm=4`, `untyped_mem_m_sdm=4`, `waitpkg_r32_sdm=4`

---

## Remaining Deferred Items

- **APX REX2 / EVEX-promoted GP forms (`0xD5` REX2 prefix in 64-bit, registers `r16`–`r31`, NDD/NF):** Next-gen Intel APX extension; outside baseline x86-64 GP ISA.
- **SGX (`encls`/`enclu`/`enclv`):** Intel enclave-only extension; deferred.
- **MPX (`bndmk`/`bndcl`/`bndcu`/`bndcn`/`bndmov`/`bndldx`/`bndstx`):** Hardware-deprecated Intel extension; deferred.
- **x87 / MMX / SSE / AVX / AVX-512 / FMA / AMX / `wait`/`fwait` (`9B`):** Belong to Lane 2 (x86 SIMD/FP).

---

## Oracle Disagreements Adjudicated (Intel SDM)

1. **`int 3` (`CD 03` vs `CC`):** Intel SDM Vol. 2A defines `CC` (`INT3`) and `CD 03` (`INT 3`) as distinct encodings; Sapphire preserves explicit `CD 03` for `int 3` and `CC` for `int3` (NASM convention).
2. **`mov ds, ax` in 32/64-bit (`8E D8` vs `66 8E D8`):** Intel SDM Vol. 2B (`8E /r`, footnote `**`) states `0x66` is optional; Sapphire emits canonical `8E D8` (matching GNU `as`).
3. **`ljmp fword [rsi]` / `lcall fword [rsi]` in 64-bit (`FF 2E` vs `48 FF 2E`):** Intel SDM Vol. 2A specifies `FF /5` for `m16:32` (`fword`, 6 bytes) and `REX.W FF /5` for `m16:64` (`tword`, 10 bytes); Sapphire matches Intel SDM and GNU `as`.
4. **`push fs` / `push es` in 32-bit (`0F A0`/`06` vs `66 0F A0`/`66 06`):** Intel SDM Vol. 2B specifies default 32-bit operand size in 32-bit mode; Sapphire matches Intel SDM and GNU `as`.
5. **`ud0` (`0F FF /r`):** Accepted by GNU `as` and Intel SDM; LLVM 23 rejects mnemonic `ud0` (implemented in Sapphire encoder and disassembler; verified against GNU `as`/`objdump`).
6. **No silent immediate or displacement truncation:** `llvm-mc` silently truncates out-of-range immediates (e.g., `mov al, 0x100` -> `b0 00`, `add cl, -0x80000001` -> `80 c1 ff`, `ret 0x10000` -> `c2 00 00`) and out-of-range bare displacements (e.g., `add qword [-0x80000001], 1`), and accepts negative unsigned counts (`shl dl, -0x80`, `bt`, `int`, `rorx`, `hreset`). Sapphire rejects all out-of-range immediates and displacements via `imm_fits_sz` (matching GNU `as --fatal-warnings` on positive overflows and Intel SDM sign-extension semantics).
7. **Illegal `[rip + reg]`:** `llvm-mc` silently drops `rip` in `[rip + rax]` (encoding `[rax*1 + 0]`); Sapphire, GNU `as`, and Intel SDM reject it.
8. **64-bit `mov rax, [imm64]` -> `movabs`:** `llvm-mc`/GNU `as` auto-promote 64-bit absolute moffs on `mov`; Sapphire requires explicit `movabs` (NASM convention).
9. **Intel SDM `#UD` forms accepted by `llvm-mc`:** `LOCK` on register destinations (`lock add rcx, rcx`), `mov cs, r/m`, `tpause`/`umwait` with `r64` (Intel SDM & GNU `as` require `r32`), and 16-bit near indirect `jmp`/`call word [rsi]` in 64-bit mode are rejected by Sapphire.
10. **Memory size keywords where `llvm-mc` disagrees with Intel SDM / GNU `as`:** `rstorssp`/`clrssbsy` take `m64` (`qword`, matching Intel SDM & GNU `as`; `llvm-mc` expects `dword ptr`); `bound r16, m16&16` takes `dword` (matching Intel SDM & GNU `as`; `llvm-mc` expects `word ptr`); `invlpg`/`clflush*`/`clwb` take untyped `m`; `movsxd ecx, ecx` is accepted per Intel SDM & GNU `as`; `push`/`pop`/`movzx`/`movsx` require explicit memory size keywords in Sapphire rather than guessing.
11. **Deferred EVEX & TBM forms:** `llvm-mc` encodes APX NDD (`imul cx, dx, [rsi]`, `shl dl, [rsi]`) with `0x62` EVEX and AMD TBM `bextr r, r/m, imm`; both are deferred extensions.
12. **Oracle encoding disagreements (`matches_gas_encoding`):** Commutative `xchg r, r` (`86 d4` vs `86 e2`, Sapphire matches GNU `as`), 16-bit `ret imm16` / `retf imm16` (`c2`/`ca` without LLVM's spurious `66` prefix, matching GNU `as` & Intel SDM), and 32-bit `push`/`pop` sreg (`1e`/`1f`, matching GNU `as` & Intel SDM). Any case where `llvm-mc` and GNU `as` agree (`lb == gb`) is never adjudicated and must match byte-for-byte (canonical MR form for reg-reg `mov`/ALU, `66 f0` prefix order for 16-bit `lock`).
