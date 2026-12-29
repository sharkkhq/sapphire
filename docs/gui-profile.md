# Freestanding GUI executables

`examples/gui_profile/` is a named Hydro GUI application. Its `sapphire.toml`
selects `main.asm`; that file contains only declarative `org`/`emit` glue and
imports `app.hydro`. The named Hydro function `app.desktop` is passed to
`std/host_exe.asm`: no native instructions, executable headers, section sizes,
platform import tables, or termination code are handwritten by the application.

```sh
cd examples/gui_profile
../../sapphire build gui -t sysv_x64 -o /tmp/gui
../../sapphire build gui -t aapcs64 -o /tmp/gui-a64
../../sapphire build gui -t darwin_x64 -o /tmp/gui-mac-x64
../../sapphire build gui -t darwin_a64 -o /tmp/gui-mac-a64
../../sapphire build gui -t win64_a64 -o /tmp/gui-arm64.exe
../../sapphire build gui -t win64_x64 -o /tmp/gui-x64.exe
```

`header_gui` takes `gui_entry`, `gui_text_end`, `gui_data_start`, `gui_data_end`
and `mem_end`. `start_gui(entry_fn)` calls `ExitProcess` on Windows; other
platforms use `start_main(entry_fn)`. The example uses `app.desktop` as its
named Hydro entry, then emits application text, `gui_data`, optional initialized
application data and `gui_end`, in that order. `gui_data_end` is the start of
BSS; the example reserves 4096 bytes there and adds that size to `mem_end`.
The two placement regions own page alignment, the Darwin GOT/chained fixups and
the Windows GUI import tables. The example's
initialized data is an explicit 8-byte marker; it is not an allocator or runtime.

Qualification found that `header_gui` already supplies PE GUI subsystem 2,
Darwin Cocoa/Objective-C imports and strict W^X ELF/Mach-O/PE layouts. The
existing direct `.hydro` root convention is `main` plus `header` (Windows CUI
subsystem 3); it has no named-function or GUI selection in `sapphire.toml`.
The named entry here therefore uses the existing `[bin.gui]` selection and the
reusable assembly glue, without changing that convention or adding a CLI flag.
A GUI executable is incompatible with relocatable `--emit obj`; `org` reports
that diagnostic. The example explicitly sets Windows heap reserve/commit to
zero; it does not add libc or a heap runtime. The existing GUI import surface is
`KERNEL32.dll!ExitProcess`, `USER32.dll` and `GDI32.dll` on Windows, and
`libSystem`, `libobjc`, AppKit and CoreGraphics on Darwin. Linux has no dynamic
imports. Windows `start_gui` calls `ExitProcess` with the entry's return value.

`bash tests/test_gui_profile.sh` cross-builds all six ABIs and inspects ELF,
Mach-O and PE headers, entry points, permissions, BSS and imports. It executes
initialization, a typed event callback and exit 0 on native Linux x64 and Linux
ARM64 via QEMU when available. Darwin and Windows are cross-build-only; no
window server, Darwin loader, or Windows runtime is implied by those checks.
