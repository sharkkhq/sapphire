# Sapphire by task

Start with the [first program and expected output](../README.md#run-your-first-program). The commands below run from the repository root on Linux x86-64 after `make`. For another host, check [bootstrap requirements](../bootstrap/README.md) first.

## Build

```sh
./sapphire inspect plan tests/fixtures/qualification/fold.hydro
./sapphire build -t sysv_x64 tests/fixtures/qualification/fold.hydro -o fold
chmod +x fold && ./fold; echo $?
```

Compare the resolved target and manifest with the [program](../tests/fixtures/qualification/fold.hydro). This fixture returns **47** as its process status, not a line of text. Use `./sapphire --help` for commands and `./sapphire inspect abi` for register maps.

- [Assembly syntax and layout](bare-metal-assembly.md) · [Portable CPU operations](portable-assembly.md) · [ABI profiles](abi-profiles.md) · [Scoped extensions](scoped-assembly-extensions.md)
- [Local packages](packages.md) · [Link plans and regions](link-plan.md) · [Standard library discovery](../std/README.md)

## Check and Prove

```sh
./sapphire check --prove -t sysv_x64 tests/fixtures/qualification/fold.hydro
```

Expect **one proven property**, the postcondition on `finish`. The embedded solver needs no external install. A `BOUNDED` result covers only the stated bound; `TRUSTED` is an assumption. Neither is `PROVEN`.

- [Static checks and repair](assembly-guidance.md) · [Proof syntax](formal-verification.md) · [Solver selection and evidence limits](sapphire-2.0-verification.md)
- [Test suites](testing.md) · [Fuzz targets](fuzzing.md) · [Embedded solver provenance](../third_party/unown/README.md)

## Render with Bifrost

Start with [Bifrost capabilities](bifrost.md) to choose an API and driver. Inspect UI regions with `./sapphire inspect api std/bifrost/ergo.asm --filter ui2d`. For a headless comparison, run:

```sh
bash tests/gfx/test_bifrost_draw2d_mapping.sh
```

The [draw2d migration](draw2d-to-bifrost-migration.md) explains which operations must match exactly and where rendered pixels may differ. Use `qemu-aarch64` for the second CPU architecture. A passing CPU run is not a live GPU result.

- [Portable shader instructions and lowering](portable-gpu-shaders.md) · [Hydro shader bindings](hydro-shaders.md) · [Window integration](window-vm-hydro.md)
- [Materials and glTF](material-and-gltf.md) · [Scene snapshots](scene-snapshot-lsht.md) · [GLYF fonts](glyf-v3.md) · [VEX vectors](vex-v1-format.md)

## Write Hydro

```sh
./sapphire new project hello
```

This creates `hello/sapphire.toml` and `hello/src/main.hydro` in a new `hello` directory. Edit `main` and run `./sapphire run hello/src/main.hydro`. No separate Hydro installation is required.

- [Hydro CLI and module inspection](../tools/hydro/README.md) · [Language reference](hydro-language.md) · [When to use assembly](hydro-vs-assembly.md) · [GUI entry profile](gui-profile.md)

## Debug with Defogger

```sh
make defogger
./sapphire build --debug tests/fixtures/qualification/fold.hydro -o fold
./defogger info ./fold summary
./defogger disas ./fold _start 4
```

Compare the entry address with the first instruction. No tracing privileges are needed. See [Defogger workflows](../tools/defogger/README.md) for the terminal, live and automation interfaces.

- [Source sidecars](defogger/defogger-format.md) · [Trace storage](defogger/ktr-format.md) · [Kscript](defogger/kscript.md) · [Runtime contracts](defogger/contracts-runtime.md)
- [Replay](defogger/record-replay.md) · [Differential debugging](defogger/differential.md) · [Memory](defogger/memory.md) · [Allocation tracking](defogger/allocation.md) · [Windows](defogger/windows-debug.md)
- [GPU debugging and safety](defogger/gpu.md) · [Capture](defogger/gpu-capture.md) · [GPU replay](defogger/gpu-replay.md) · [Wave state](defogger/gpu-waves.md) · [GPU performance](defogger/gpu-perf.md)

## Package & Release

Run `python3 tools/version.py --release-tag` to identify the manifest tag. Choose the [host archive and verification procedure](release-packaging.md). Keep native runs, emulated runs and file-format inspection separate when reporting coverage.

- [Release notes](../RELEASE_NOTES.md) · [2.0 source migration](sapphire-2.0-migration.md) · [EXE1 format](exe-v1-format.md)
- [Offline qualification](qualification.md) is a separate gate. Building archives does not qualify or publish a revision.

## Maintainer reference

Use the guides above for active workflows. These specifications cover lower-level boundaries:

| Boundary | Reference |
| --- | --- |
| CPU and SIMD | [Feature gates](simd-spec.md), [x86 GP](isa-coverage/x86-gp.md), [x86 SIMD](isa-coverage/x86-simd.md), [A64 base](isa-coverage/a64-base.md), [A64 FP/SIMD](isa-coverage/a64-fpsimd.md) |
| Storage and collections | [VM buffers](vm-buffer.md), [heaps](ds-heap.md), [JSON and parsing](json-and-parse.md), [atomic files](atomic-file.md), [async files](async-file.md) |
| Processes and networking | [Detached processes](detached-process.md), [client APIs](std-net-client.md), [overlay networking](std-net-overlay.md) |
| Asset formats | [SPK](spk-spec.md), [TEX](tex-spec.md), [MEX](mex-spec.md), [Corphish](corphish-spec.md) |
| Debugger internals | [Architecture](defogger/architecture.md), [portable x86 modes](defogger/portable-x86-decode.md), [KDP](defogger/kdp.md), [hardware descriptions](defogger/khd.md), [GDB RSP](defogger/rsp.md) |

## Historical reports and research

These records describe particular revisions, machines or investigations, not current support guarantees.

- [Documentation baseline](doc-inventory.md) · [draw2d freeze](draw2d-freeze-baseline.md) · [Hydro complexity audit](hydro-complexity-audit.md)
- [Milestone 6 inventory](milestone6-inventory.md) · [Milestone 7 seed provenance](milestone7-seed-provenance.md) · [Milestone 8 downstream checks](milestone8-downstream.md) · [Milestone 9 benchmarks](benchmarks/milestone9/README.md)
- [RDNA2 audit](rdna2-feature-audit.md) · [Intel architecture research](intel-gpu-architecture.md) · [Debugger investigations](defogger/research/)
