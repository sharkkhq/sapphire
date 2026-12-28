# Milestone 8 — downstream verification

The six projects now import canonical Hydro directly. This is **not a green release gate**. The tests below distinguish a successful import, emitted code, execution, and verification. No compiler, stdlib, bootstrap, gitlink, or third-party changes are part of these commits.

| Repository | Base | Migration | Tracked generated companions removed |
|---|---|---|---:|
| Ruby | `8097ce376ec9369366fdac71c2ace39a55ff9888` | `c4cbfdc79bed505753b709305ce0db627e86f935` | 32 |
| Chai | `aecbe4d1b4e9897f96ca42c86213541172c9f560` | `f68dfdb04befeaa138d48d338119feb973baae7c` | 13 |
| Abra | `519523559cab4afe122f8afb815a8918e6eee188` | `a947bcb1a56138270bd33635f3408bdedf557f90` | 0 |
| Espresso | `709742b2cc944e8f8270f25b9816b7ffcf51786b` | `7a9292fed6f5bec01cd74fdca06985409f585968` | 27 |
| Milotic | `9e61ac5cb4072d994786502b72ca0f040162c6c0` | `4865d75dc634591fa792c3765f803ab231e772da` | 0 |
| Regigigas | `53aa5794deabf4ab41e41636368a2a86f1149066` | `778b3851edf638d3404abd1ca9acce3c62c80a85` | 18 |

All 90 deleted files had a Hydro generator header. Abra still generates bundled content and version **source**, and Milotic still packages bytecode. Ruby's dirty nested checkouts (including `exe` at `7788d6b11bb9ae0da09be56d4ceb88a100dd2dfc`) and Regigigas's `asset_compare.hydro` and related `codec_mex.hydro` edits were present during testing, not staged. This was a working-tree run, not a clean-clone claim.

## Private compiler (Linux x86-64)

From the Sapphire root, in order. The shared checkout changed during the run. These are **successive snapshots**, not steps to recreate old source from a single HEAD. The installed `./sapphire` was neither used nor replaced.

```sh
mkdir .m8run
./bootstrap/sapphire-sysv_x64 build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o .m8run/s1
chmod +x .m8run/s1
.m8run/s1 build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o .m8run/sapphire
chmod +x .m8run/sapphire
.m8run/sapphire build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o .m8run/s3
cmp .m8run/sapphire .m8run/s3
ln -s ../std .m8run/std
.m8run/sapphire build --no-cache --no-legacy-hydro-text --target sysv_x64 src/sapphire.asm -o .m8run/latest -m .m8run/map
chmod +x .m8run/latest
.m8run/latest build --no-cache --target sysv_x64 src/sapphire.asm -o .m8run/final -m .m8run/final.map
chmod +x .m8run/final
.m8run/final build --no-cache --target sysv_x64 src/sapphire.asm -o .m8run/final2
cmp .m8run/final .m8run/final2
export SAPPHIRE=$PWD/.m8run/final SAPPHIRE_ROOT=$PWD
ulimit -c 0
```

- `c765b6398a6b8596ac5e76e088c3f6858e253212` plus local changes: first two stages differed at byte 502350; stages 2/3 matched (`2cc568bc0256fb57132e860bcac86dbf50d36c08ac4f7ddf76bd7cda9bbf6107`).
- `8c078bf14be5487f3c12c25cc96816758c4ee5a6` plus local changes: `latest` SHA-256 `68f1897ed16c818eb07ecfe1dd9015884261dff36b59e3fcb4dc60193cb59f54`.
- **Evidence below**: `807aaeac28ce46423f26014be3c0f7d548664b02`, `git diff HEAD src | sha256sum` = `4c57a6f29b14affa25a3aac466e8abbe1a919bb99b1bbacc6ca7e8a57663c34c` (direct_expr/lower/shader/stmt); std/net/tls.hydro also dirty. `final` and `final2` identical, SHA-256 `1c9849629e1bbaede5460729fc0955d37bbd8c58c041ccac07ef2dad33936ade`.

## Ruby boot evidence

```sh
(cd ../ruby && make -kj2 check direct uefi wx)
(cd ../ruby
 build/gcheck uefi --arch x86_64 build/BOOTX64.EFI
 build/gcheck uefi --arch aarch64 build/BOOTAA64.EFI
 build/gcheck arm64-image --image build/Image --kernel-elf build/ruby-arm64.exe
 timeout 18 python3 tools/ci/run_qemu.py --arch x86_64 --image build/ruby-pvh.elf --expect '[RUBY] M0 OK arch=x86_64'
 timeout 18 python3 tools/ci/run_qemu.py --arch aarch64 --image build/Image --expect '[RUBY] M0 OK arch=aarch64'
 "$SAPPHIRE" check --emit exe --prune --no-simd -I build --target sysv_x64,aapcs64 --contracts src/spine.asm
 "$SAPPHIRE" check --no-simd --pin-safe --target sysv_x64,aapcs64 --contracts tools/ci/boot_common_check.asm
 sha256sum build/{BOOTAA64.EFI,BOOTX64.EFI,Image,ruby-pvh.elf,ruby-arm64.exe,ruby-x64.exe,ap_tramp16_x64.bin}
)
```

`make` returned 2: G5 and both G3 W^X checks passed; G1 returned 255 even directly (target headings only). A custom output directory separately failed G1 because `run_g1_check` passes literal `-I build`. Boot-common contracts returned 1 for clobbers in `sgex.header_crc32c`, `bpt.pt_alloc_page`, and on AArch64 also `sgex.validate` and `gl.gex_copy_segments`. Both PE checks passed (subsystem 10, entry 0x1000); Image contains the ARM kernel verbatim. Both **direct** QEMU boots passed one M0 test each (raw 33/0); no firmware boot claim.

| Default build artifact | Bytes | SHA-256 |
|---|---:|---|
| BOOTAA64.EFI |49152|`3a3863dbdcea59008921b4aff1b9704e0c757377b7a01ee99c33f5734941d4a1`|
| BOOTX64.EFI |49152|`00cdd1b0612b4615ac3e14555017e629385687f38ff59c6afaffc70185fd7837`|
| Image |250240|`2803c50050aa0f1518319a9020e8c97878ccdec93dee9ec1570081d6db59b087`|
| ruby-pvh.elf |250306|`20830b3bd0e94460991aaa39b5ff88082b830b33a5da098e017defa05c19ed3c`|
| ruby-arm64.exe |221562|`533e715ae7582b4c2f759e92eb94adeb9a4a7c8adfd4517efdb728ca3c83f20e`|
| ruby-x64.exe |225730|`52284cc84964af86f345ec53a2c74dd9c383a18fcc040b6dc1a304093fd49aa9`|
| ap_tramp16_x64.bin |238|`bd35726775524bddf397fb5c8ab7dafacd7c5fd156c189c3026857752f58e664`|

## JITs, layouts and native tests

```sh
timeout 80 make -C ../chai -kj2 BUILD_DIR=../sapphire/.m8run/proofchai SAPPHIRE_FLAGS=--no-cache test-m0-x64 test-m0-a64 test-conformance-x64 cli
timeout 80 make -C ../espresso -kj2 BUILD_DIR=../sapphire/.m8run/proofespresso SAPPHIRE_FLAGS=--no-cache test-m0 test-m0-arm64 cli
timeout 80 make -C ../abra -kj2 BUILD_DIR=../sapphire/.m8run/proofabra cli test
timeout 80 make -C ../milotic -kj2 BUILD_DIR=../sapphire/.m8run/proofmilotic lib-all test
(cd ../abra && mkdir -p ../sapphire/.m8run/proofabra/home && HOME=$PWD/../sapphire/.m8run/proofabra/home ../sapphire/.m8run/proofabra/test_suite_x64)
.m8run/proofabra/abra_x64 chai -c 'print(sum(x*x for x in range(100)))'
(cd ../chai && "$SAPPHIRE" check --no-cache --check-unemitted --failures-only --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 --contracts chai/jit_rt.asm)
(cd ../chai && printf 'import "src/core.hydro" as core\nassert core.VmState.SIZE == 768\nassert core.VmState.gc_gen == 760\nassert core.CallFrame.SIZE == 80\n' | "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
(cd ../espresso && printf 'import "src/core.hydro" as core\nassert core.VmState.SIZE == 768\nassert core.VmState.jit == 720\nassert core.JsCallFrame.SIZE == 88\n' | "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
(cd ../espresso && printf 'import "src/jit.hydro" as jit\nassert jit.JitState.SIZE == 328\nassert jit.JitState.threshold == 44\n' | timeout 16 "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
(cd ../milotic && printf 'import "./types.hydro" as mt\nassert mt.Rect.SIZE == 16\nassert mt.CssRule.SIZE == 104\nassert mt.StyleDecl.SIZE == 36\n' | "$SAPPHIRE" check --no-cache --target sysv_x64,aapcs64 -)
```

All four make invocations returned 2. All layout assertions passed both targets; changing Espresso's VM size to 767 failed as expected. Import checks do not execute JIT code.

- **Chai:** both M0 tests and all 61 native CPython comparisons passed, including hot loop/OSR and generator JIT cases. Seven `jit_rt` contracts proven per ABI. AArch64 CLI and dynamic CLI fail with out-of-range ADR (first `src/re_vm.hydro:109`).
- **Espresso:** compiler SIGSEGV building both CLIs and both M0 binaries. No runtime JIT or interpreter parity claim. `printf 'import "src/jit_t2.hydro" as codegen\n' | "$SAPPHIRE" check --target sysv_x64,aapcs64 -` in Espresso passed; equivalent Chai imports `jit_x64` and `jit_a64` passed. Cached `jit` import timed out at 16 s; the uncached layout probe above passed.
- **Abra:** native embedded Chai printed 328350. Native suite passed metrics then failed malformed UTF-8 adjacent to JSON escape (`tests/test_suite.hydro:238`). AArch64 diagnostics include ADR range and `std/compress/gzip.hydro:120` operand form.
- **Milotic:** moving render/API data out of executable text eliminated the AArch64 branch alignment failures. SysV/AAPCS64/Darwin x64/Win64 A64 object builds, native libraries and H1–H7 passed. `virtual_test.c:122` failed on `milotic_virtual_refresh`; later make recipes did not run.

## Regigigas and compiler cross-review

```sh
(cd ../regigigas
 for a in sysv_x64 aapcs64; do
  for n in gpu_shader pt_fast pt_shading; do
   o=../sapphire/.m8run/proof$n.$a
   "$SAPPHIRE" build --no-cache --target "$a" --prune --opt max tests/test_$n.asm -o "$o" -m "$o.map" && chmod +x "$o" &&
    if test "$a" = aapcs64; then qemu-aarch64 "$o"; else "$o"; fi
  done
 done
)
for r in espresso regigigas; do
 (cd ../$r; f=src/main.asm; if test "$r" = espresso; then f=cli/espresso.asm; fi
 timeout 18 gdb -nx -batch -ex run -ex 'x/i $pc' -ex 'info registers rdi rsi' --args "$SAPPHIRE" build --no-cache --target sysv_x64 --opt max --prune "$f" -o ../sapphire/.m8run/$r.out)
done
```

- Both shader runs and both `pt_fast` runs passed. Adreno A7xx 768 bytes/8 full registers/8192 LDS bytes, RDNA3 512 bytes/40 registers, SPIR-V 4788 bytes (`0x07230203`), shader IR 360 bytes, CPU AOT 3630 x64 / 2572 A64 bytes. Bifrost CPU execution passed, not physical GPU execution. The kernel is **handwritten assembly**; this does not validate all of `direct_shader.asm`. Both `pt_shading` binaries faulted (139); this is distinct from a compiler crash. Earlier `make -C ../regigigas -kj2 BUILD_DIR=../sapphire/.m8run/regigigas all test-gpu-shader` on the first compiler also hit stdlib clobber violations before the shader recipe; direct builds are not a waiver.
- Both full application compiler crashes stopped at `0x4982a7` inside `core.find_mod_alias` (map range `0x498209..0x49835f`), reading a name through `rdi=0x1e` (Espresso) or `0x1a` (Regigigas). These look like numeric IDs. Later concurrent edits to `direct_lower.asm` explicitly retain lexical names for `SYM_ALIAS`. Retest both roots before calling this fixed. A later `.m8run/final build --no-cache --target sysv_x64 src/sapphire.asm -o .m8run/review -m .m8run/review.map` at src diff SHA-256 `5fde9f48876cb5f7bdb5180847c25d8c460a36f11b815308073f5fea73064de6` failed with unresolved symbols starting at `regalloc.asm:256`; it did not replace the verified private compiler. Repeating that command after `8a6a28f4fd890ea84e6c0d4e4e3fca0647e85073` (working src diff `8a38c55fa2947b414318338febf7ec0e358d68d863fcb7f5b26efd8d2954efc1`) hit the same first error. That commit changes signed compound operations and SIMD immediates, not the alias lookup or ADR selection.
- `direct_expr.symbol_address` still selects ADR, not a page-relative pair, for AArch64. Changes to SIMD immediate construction do not extend its ±1 MiB reach. The new implicit jump-table folding in `direct_lower` does not align arbitrary explicit embedded data. Neither the shader changes nor the compound-assignment changes establish a cause for the UTF-8, virtual refresh or shading failures.
- Follow-up gates: Sapphire should type-check alias payloads and range-check address forms before emission; keep contract and layout failures visible. VAPOR can compare nested re-exports, malformed string escaping, virtual lists and shading inputs across targets. Defogger can compare the emitted address/branch forms and trace the first divergent buffer or pointer in the three runtime failures; it cannot validate a binary the compiler never emitted. These are proposed checks, not claimed runs.
