# x86 General-Purpose (16/32/64-bit) ISA Coverage Ledger

- **Audit harness:** `tools/isa_audit/x86_gp.py` (`--quick` default: 3,088 valid forms + 109 invalid forms; `--full`: 3,654 valid forms + 109 invalid forms)
- **Runner / Makefile target:** `tests/test_isa_x86_gp.sh` / `make test-isa-x86-gp`
- **Oracles:** `llvm-mc` (LLVM 23.1.3; `-triple=x86_64`, `-triple=i386`, `-triple=i386-unknown-unknown-code16`, `-x86-asm-syntax=intel -output-asm-variant=1`) and GNU `as` + `objcopy` (`.intel_syntax noprefix`, `.code16`/`.code32`/`.code64`), adjudicated against Intel SDM Vol. 2 where oracles disagree.
- **Status note:** All fixes are on branch `audit-x86-gp` (base `52ee4ca`) in `src/x86_enc.asm` and `src/x86_dis.asm`.

---

## Per-Mnemonic Coverage Matrix

| Category | Mnemonic(s) | Forms Tested | Widths | CPU Modes | Status |
|---|---|---|---|---|---|
| ALU Group 1 | `add`, `or`, `adc`, `sbb`, `and`, `sub`, `xor`, `cmp` | `r,r`, `r,m`, `m,r`, `r,imm8`, `r,imm`, `acc,imm`, `m,imm8`, `m,imm`; AH–DH, SPL–DIL, R8B–R15B, R8–R15 | 8/16/32/64 | 16/32/64 | **fixed** (reg-size mismatch check; 16-bit `ax, imm8` canonical `83 /r ib`; imm range validation; `LOCK` opt-in for mem-dest except `cmp`) |
| Unary | `not`, `neg`, `inc`, `dec` | `r`, `m`; 16/32-bit short `40+r`/`48+r` vs 64-bit `FF /0..1` | 8/16/32/64 | 16/32/64 | **fixed** (`not`/`neg` mem encoder + `LOCK` opt-in; `F6`/`F7` disassembler) |
| Test | `test` | `r,r`, `m,r`, `r,m`, `acc,imm`, `r,imm`, `m,imm` | 8/16/32/64 | 16/32/64 | **fixed** (`test r,m` alias; reg-size validation; `A8`/`A9` & `F6`/`F7 /0` disassembler) |
| Mul/Div | `mul`, `div`, `idiv`, `imul` | 1-op `r`/`m` (8/16/32/64); 2-op `imul r,r/m`, `imul r,imm`; 3-op `imul r,r/m,imm8/16/32` | 8/16/32/64 | 16/32/64 | **fixed** (1-op mem operand encoder; `F6`/`F7 /4..7` disassembler) |
| Shifts & Rotates | `rol`, `ror`, `rcl`, `rcr`, `shl`, `sal`, `shr`, `sar` | `r,1`, `r,cl`, `r,imm8`, `m,1`, `m,cl`, `m,imm8` | 8/16/32/64 | 16/32/64 | **fixed** (`rcl`/`rcr` added; memory destination support; imm8 range validation) |
| Double Shifts | `shld`, `shrd` | `r,r,imm8`, `r,r,cl`, `m,r,imm8`, `m,r,cl` | 16/32/64 | 16/32/64 | **fixed** (implemented encoder + `0F A4/A5/AC/AD` disassembler) |
| Bit Ops | `bt`, `bts`, `btr`, `btc` | `r,r`, `m,r`, `r,imm8`, `m,imm8` | 16/32/64 | 16/32/64 | **fixed** (`LOCK` opt-in for `bts`/`btr`/`btc` mem only, rejecting `lock bt`; imm8 range validation) |
| Bit Scan/Count | `bsf`, `bsr`, `popcnt`, `lzcnt`, `tzcnt` | `r,r`, `r,m` | 16/32/64 | 16/32/64 | **pass** |
| MOV Family | `mov`, `movabs` | `r,r`, `r,m`, `m,r`, `r,imm`, `m,imm`, `movabs r64,imm64`, `sreg`/`cr`/`dr` moves | 8/16/32/64 | 16/32/64 | **fixed** (`movabs` added; `[rip+disp]` fix; `mov cs, r/m` rejected; imm range validation) |
| Extend Moves | `movzx`, `movsx`, `movsxd` | `r16/32/64, r/m8`, `r32/64, r/m16`, `movsxd r64, r/m32` | 8/16/32/64 | 16/32/64 | **pass** |
| LEA | `lea` | `r16/32/64, [mem]` incl. SIB, disp8/32, `[rip+disp]` | 16/32/64 | 16/32/64 | **fixed** (`[rip+disp]` fix) |
| Atomic / Swap | `xchg`, `cmpxchg`, `xadd`, `cmpxchg8b`, `cmpxchg16b`, `bswap` | `xchg r,r` (incl. `90+r`), `r,m`, `m,r`; `cmpxchg`/`xadd r/m,r`; `cmpxchg8b m64`; `cmpxchg16b m128`; `bswap r32/64` | 8/16/32/64/128 | 16/32/64 | **fixed** (implemented `xchg`/`cmpxchg`/`xadd`/`cmpxchg8b`/`cmpxchg16b` encoder + disassembler + `LOCK` opt-in) |
| Conditionals | `cmovcc`, `setcc`, `jcc` (all 16 CCs + all 30 aliases) | `cmovcc r,r/m` (16/32/64); `setcc r/m8`; `jcc` short `rel8` & near `rel16`/`rel32` | 8/16/32/64 | 16/32/64 | **fixed** (`setcc byte [mem]` encoder support) |
| Control Flow | `jmp`, `call`, `ljmp`, `lcall`, `ret`, `retn`, `retf`, `retfq` | direct rel8/16/32, indirect `r`/`m`, far `seg:off` (16/32), far indirect `m16:*`, `ret/retf imm16` | 16/32/64 | 16/32/64 | **fixed** (`ljmp`/`lcall` `dword`=`m16:16` size fix; `ret imm16` range check & `C2` disassembler) |
| Loops & Frame | `loop`, `loope`/`loopz`, `loopne`/`loopnz`, `jcxz`, `jecxz`, `jrcxz`, `enter`, `leave` | `rel8` (incl. `0x67` per mode); `enter imm16, imm8`; `leave` | 16/32/64 | 16/32/64 | **fixed** (`loope`/`loopz`/`loopne`/`loopnz`/`jcxz`/`jecxz`/`jrcxz`/`enter` encoder + `C8`/`E0..E3` disassembler; `jcc` fallthrough to `.chk_loop`) |
| Interrupts | `int`, `int3`, `int1`/`icebp`, `into`, `iret`, `iretw`, `iretd`, `iretq` | `int imm8`, zero-op forms | 16/32/64 | 16/32/64 | **fixed** (`int imm8` range validation) |
| Stack & Flags | `push`, `pop`, `pushf`/`popf`, `pushfw`/`popfw`, `pushfd`/`popfd`, `pushfq`/`popfq`, `lahf`, `sahf` | GP reg (mode-checked), mem (`FF /6`, `8F /0`), `push imm8/16/32` (`6A`/`68`), segment regs (`es..gs`, mode-checked) | 16/32/64 | 16/32/64 | **fixed** (complete `push`/`pop` encoder, validation, and disassembler; flag instructions added) |
| String Ops | `movs*`, `stos*`, `lods*`, `cmps*`, `scas*`, `ins*`, `outs*` + `rep`/`repe`/`repne` | all widths `b`/`w`/`d`/`q` (64-bit for `q`) | 8/16/32/64 | 16/32/64 | **fixed** (`cmpsw/d/q`, `scasw/d/q` encoder; `A5/A6/A7/AB(REX.W)/AD/AE/AF` disassembler) |
| I/O | `in`, `out` | `al/ax/eax, imm8|dx` and `imm8|dx, al/ax/eax` | 8/16/32 | 16/32/64 | **pass** |
| Sign-Extend | `cbw`, `cwde`, `cdqe`, `cwd`, `cdq`, `cqo` | zero-op | 16/32/64 | 16/32/64 | **fixed** (encoder + `98`/`99` disassembler) |
| System / Misc | `nop` (`90` & `0F 1F /0`), `pause`, `hlt`, `cli`, `sti`, `cld`, `std`, `clc`, `stc`, `cmc`, `cpuid`, `rdtsc`, `rdtscp`, `rdmsr`, `wrmsr`, `rdpmc`, `wbinvd`, `invd`, `clts`, `swapgs`, `syscall`, `sysret`/`q`, `sysenter`, `sysexit`/`q`, `xgetbv`, `xsetbv`, `ud2`, `lfence`, `mfence`, `sfence`, `sgdt`, `sidt`, `lgdt`, `lidt`, `invlpg`, `sldt`, `str`, `lldt`, `ltr`, `verr`, `verw`, `lar`, `lsl`, `rdfsbase`, `rdgsbase`, `wrfsbase`, `wrgsbase`, `rdrand`, `rdseed`, `movbe`, `crc32` | zero-op, 1-op reg/mem, 2-op reg/mem | 8/16/32/64 | 16/32/64 | **fixed** (`swapgs` 64-bit-only check; `clc`/`stc`/`cmc` disasm; `rdrand`/`rdseed`/`movbe`/`nop r/m` encoder + disassembler) |
| Addressing Modes | `[base]`, `[base+disp8/32]`, `[base+idx*s+disp]`, `[idx*s+disp32]`, `rsp`/`r12` SIB, `rbp`/`r13` disp, `[rip+disp]`, `[abs disp32]`, `0x67` overrides, 16-bit ModRM table, `[seg:...]` | 33 modes in 64-bit, 21 in 32-bit, 18 in 16-bit | 16/32/64 | 16/32/64 | **fixed** (`[rip+disp]` constant displacement bug in `resolve_mem`) |
| Prefixes | `lock`, `rep`/`repe`/`repne`, `es:`..`gs:`, `0x66`, `0x67` | legal lockable mem-dest ops + rejection of illegal `lock` | 16/32/64 | 16/32/64 | **fixed** (`LOCK` legality enforcement in `encode_stmt`) |
| Negative / Invalid | 109 invalid forms across 9 categories (`inv_mem2mem`, `inv_rex_hi8`, `inv_sib`, `inv_scale`, `inv_size`, `inv_imm`, `inv_mode64_in_32`, `inv_in_64`, `inv_lock`, `inv_operand`) | explicit non-zero exit + diagnostic | all | 16/32/64 | **rejected-as-invalid** (109/109) |

---

## Deferred Items

- **BMI1 / BMI2 / ADX (`andn`, `bextr`, `blsi`, `blsmsk`, `blsr`, `bzhi`, `mulx`, `pdep`, `pext`, `rorx`, `sarx`, `shlx`, `shrx`, `adcx`, `adox`):** Not advertised in Kyogre's README or docs; VEX-encoded GP extensions deferred to a future BMI/ADX feature pass.
- **Legacy BCD / 16/32-bit-only niche instructions (`aaa`, `aad`, `aam`, `aas`, `daa`, `das`, `bound`, `pusha`/`popa`, `lds`/`les`/`lfs`/`lgs`/`lss`, `xlat`/`xlatb`, `arpl`, `salc`):** Deferred; not advertised and rarely used in modern bare-metal/64-bit code.
- **Direct memory-offset (`moffs`) short forms `A0`–`A3` (`mov al/ax/eax/rax, [abs addr]`):** Kyogre encodes `[abs disp32]` via canonical ModRM (`8A`/`8B` or `88`/`89`), which is valid in all modes and avoids 64-bit 8-byte moffs ambiguity; dedicated `A0`–`A3` short forms deferred.

---

## Oracle Disagreements Adjudicated (Intel SDM)

1. **`int 3` (`CD 03` vs `CC`):**
   - `llvm-mc` and GNU `as` fold `int 3` into 1-byte `CC` (`int3`).
   - Intel SDM Vol. 2A (`INT n / INTO / INT3 / INT1`) defines `CC` (`INT3`) and `CD 03` (`INT 3`) as distinct encodings with subtly different V8086/IOPL behavior; NASM emits `CD 03` for `int 3` and `CC` for `int3`.
   - **Decision:** Kyogre preserves explicit `CD 03` for `int 3` and `CC` for `int3` so bare-metal callers can emit either encoding deterministically.
2. **`mov ds, ax` in 32/64-bit mode (`8E D8` vs `66 8E D8`):**
   - `llvm-mc` emits `66 8E D8`; GNU `as` and Kyogre emit `8E D8`.
   - Intel SDM Vol. 2B (`MOV`, `8E /r`, footnote `**`) states that `0x66` is optional/unnecessary for `MOV Sreg, r/m16` in 32/64-bit mode.
   - **Decision:** Keep canonical shorter `8E D8` (matching GNU `as`).
3. **`ljmp fword [rsi]` / `lcall fword [rsi]` in 64-bit mode (`FF 2E` vs `48 FF 2E`):**
   - `llvm-mc` emits `48 FF 2E` (REX.W = `m16:64` = 10-byte `tword`); GNU `as` (`jmp far ptr [rsi]`) and Kyogre emit `FF 2E` (`m16:32` = 6-byte `fword`).
   - Intel SDM Vol. 2A (`JMP` `FF /5`, `CALL` `FF /3`) specifies `FF /5` for `m16:32` (`fword`, 6 bytes) and `REX.W FF /5` for `m16:64` (`tword`, 10 bytes).
   - **Decision:** Keep `FF /5` (`FF /3`) for `fword` and `REX.W FF /5` (`REX.W FF /3`) for `tword` (matching Intel SDM and GNU `as`).
4. **`push fs` / `push es` in 32-bit mode (`0F A0` / `06` vs `66 0F A0` / `66 06`):**
   - `llvm-mc` emits `66`-prefixed 16-bit pushes; GNU `as` and Kyogre emit unprefixed 32-bit default-size pushes (`0F A0`, `06`).
   - Intel SDM Vol. 2B (`PUSH`) specifies default 32-bit operand size in 32-bit mode (decrementing ESP by 4).
   - **Decision:** Keep unprefixed 32-bit encoding (matching Intel SDM and GNU `as`).
