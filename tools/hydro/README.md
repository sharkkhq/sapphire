# Hydro

Write typed systems code alongside assembly. Hydro gives you structs, pointers, multiple returns and `defer` while keeping data layout and the calling boundary visible. Sapphire builds `.hydro` files directly; you only need the standalone CLI for its own tools.

## Build a small program

From the repository root on Linux x86-64:

```sh
make
./sapphire build -t sysv_x64 tests/fixtures/qualification/fold.hydro -o fold
chmod +x fold && ./fold; echo $?
./sapphire check --prove -t sysv_x64 tests/fixtures/qualification/fold.hydro
```

Open [fold.hydro](../../tests/fixtures/qualification/fold.hydro). `fold` reads a caller-owned byte slice. `finish` promises to add one to its input. Look for `PROVEN` on **finish**; this does not prove the loop. The executable returns its computed value as exit status **47**, not text on stdout.

## Inspect a module without running it

```sh
make hydro
./hydro check tests/fixtures/qualification/fold.hydro
./hydro api tests/fixtures/qualification/fold.hydro
```

`check` reports `ok`; `api` distinguishes private `finish` from exported `fold` and `main`. Import `.hydro` sources by their canonical paths. For handwritten assembly, use the module's declared Hydro interface rather than inferring types from register names.

## Choose a boundary

- **Application:** start with `./sapphire new project hello` and edit `hello/src/main.hydro`. See [language and layout](../../docs/hydro-language.md) and [Hydro versus assembly](../../docs/hydro-vs-assembly.md).
- **Library:** inspect [the standard library](../../std/README.md) and use [link plans](../../docs/link-plan.md) to control which regions reach the image.
- **Graphics:** follow [shader bindings](../../docs/hydro-shaders.md) and [Bifrost's application paths](../../docs/bifrost.md).
- **Compiler:** start at [main.asm](main.asm), run `make test-hydro` for the focused suite, and see [contributor constraints](AGENTS.md) before changing lowering.
