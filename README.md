# Sapphire

Sapphire is a self-hosted assembler and systems toolchain for people who need to know
which registers a call can change, how much stack a routine uses, or which instructions
reach a CPU or GPU.

**Abstract notation, never machine behavior.** Name an argument by its role instead
of hard-coding a register. Keep the register writes, frame and call visible. Then
check the routine against its contract and inspect the binary you actually built.

[Build from source](bootstrap/README.md) · [Release bundles](docs/release-packaging.md) · [Task guides](docs/README.md)

## Run your first program

From a clean checkout on **Linux x86-64**, run:

```sh
make
```

No C compiler is needed. Make checks the bundled Stage-0 compiler against its
checksum, builds Stage-1 from source, then uses Stage-1 to build Stage-2. It installs
`./sapphire` only if the two builds are byte-identical.
[Bootstrap seeds](bootstrap/README.md) also cover Linux AArch64 and Apple Silicon macOS.

Save this as `hello.asm` in the repository root:

```asm
import "std/host_exe.asm" as host
import "std/os/io.asm" as io

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

message: byte "Hello, Sapphire!", 10
length = 17
align 4
main:
	do
		let fd @ abi.arg0, data @ abi.arg1, size @ abi.arg2
		frame save abi.lr, align 16
			fd = 1
			addr.near @data, message
			size = length
			invoke io.write_all
		end
		tail_invoke write_status
	end

contract write_status
	inputs abi.ret0
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
	ensures abi.ret0 == old(abi.ret0) - 17
end

write_status:
	do
		let written @ abi.ret0
		written -= length
		ret
	end

emit io.text
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
```

```sh
./sapphire run hello.asm
```

Expected stdout, including a final newline:

```text
Hello, Sapphire!
```

`io.write_all` returns the number of bytes written or a negative error. Subtracting
17 (including the newline) leaves exit status zero on success. `run` builds and
executes in one step. To keep a runnable binary instead:

```sh
./sapphire check -t sysv_x64 hello.asm
./sapphire prove -t sysv_x64 hello.asm
./sapphire build -t sysv_x64 hello.asm -o greet
chmod +x greet
./greet
```

Expect zero findings from `check`, one `PROVEN` result for `write_status` and the
same greeting from `./greet`. The proof covers the subtraction, not the I/O.

## What changes when you switch targets?

On Linux x86-64, `fd` uses `rdi` and `written` uses `rax`. On Linux AArch64,
both use `x0`. The program finishes using `fd` before the call returns a value.
That overlap is exactly why the order of register writes matters.

`./sapphire inspect abi` shows the register maps for six [64-bit ABI profiles](docs/abi-profiles.md):
`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`, `win64_a64` and `darwin_a64`.
These are compilation targets, not six native compiler distributions.

## From contract to binary

- **Check assumptions.** Declare inputs, clobbers and stack limits for static checking.
  `./sapphire check --prove` uses an embedded SMT solver for specified properties.
  [See what counts as a proof](docs/sapphire-2.0-verification.md) and [try one](docs/README.md#check-and-prove).
- **Mix languages.** Use [Hydro](tools/hydro/README.md) for typed data structures and
  systems code. Build `.hydro` directly alongside handwritten assembly and reuse the
  [standard library](std/README.md) for everything from parsing to OS calls.
- **Render on CPU or GPU.** Write [portable shaders](docs/portable-gpu-shaders.md)
  and use [Bifrost](docs/bifrost.md) for a shared rendering API. Check driver coverage
  before relying on a particular operation.
- **Inspect the result.** [Defogger](tools/defogger/README.md) disassembles binaries,
  correlates traces with source and decodes GPU packets and shader instructions.

[Open the documentation by task](docs/README.md) or run `./sapphire --help` for the command reference.
