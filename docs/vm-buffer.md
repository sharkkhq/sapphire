# Checked Growth, L0 Memory Layouts & L2 VM Buffer

`std/alloc/growth.asm`, `std/alloc/layout.asm`, and `std/alloc/buffer_vm.asm`
provide a deterministic checked-capacity policy, canonical allocator layouts,
and a page-backed growable buffer built on `std/os/vm.asm`.

## `std/alloc/growth.asm` (Layer 1, zero imports)

`region text` only; emits standalone with `emit growth.text` and is safe for the
compiler/toolchain to inline without pulling any dependency or emitting data.

```text
hydro: function next_capacity(old: u64, required: u64, element_bytes: u64): u64
hydro: function required_bytes(count: usize, stride: usize, prefix: usize): usize
hydro: function align_up(bytes: usize, alignment: usize): usize
```

`required_bytes` computes `prefix + count * stride` with checked addition and
multiplication. `align_up` rounds to a nonzero power-of-two alignment. Both
return zero for an empty result, invalid input, or overflow.

`next_capacity(old, required, element_bytes)` returns the new element capacity,
or `0` on overflow/invalid input. Policy:

1. `element_bytes == 0` → `0`.
2. `required * element_bytes` or `old * element_bytes` overflowing `u64` → `0`
   (checked with `umulh`, no division and no recursion).
3. `required <= old` → return `old` unchanged.
4. Otherwise capacity starts at `max(old, 8)` and doubles until it covers
   `required`. If doubling would overflow the element count or byte capacity,
   or the initial minimum cannot hold `element_bytes`, the result falls back to
   `required` (already proven to fit). The result always satisfies
   `capacity >= required` and `capacity * element_bytes <= U64_MAX`.

## `std/alloc/layout.asm` (Layer 0) and `std/alloc/buffer_vm.asm` (Layer 2)

`layout.VmBuffer` is a caller-owned, 40-byte header, also exported as
`vb.VmBuffer`. It holds `data`, `len`, `capacity`, `mapped_bytes`, and
`element_bytes`, each one machine word. Length and capacity count elements.
The mapping request is rounded to 4 KiB; the OS may use larger pages.

Initialize fresh storage once and destroy it before reinitializing it. Never
copy a live header to create another owner. Growth may invalidate all pointers
into the mapping; retain indices instead. Only the first `len` elements are
initialized. `append` accepts a source slice of those live elements, including
when the mapping moves. Reset and truncate do not erase retired data.

Status convention: `i64`, `OK = 0`, `ERR_INVALID = -1`, `ERR_OOM = -2`,
`ERR_OVERFLOW = -3`, `ERR_RANGE = -4` (plus negative VM errno from `destroy`).

| Routine | Signature | Behavior |
| :--- | :--- | :--- |
| `init` | `(b, element_bytes, initial_capacity) -> i64` | Validates stride `greater than zero`, zeroes header, lazily maps nothing when initial capacity is 0, else maps page-rounded `next_capacity(0, initial, stride) * stride` bytes. |
| `destroy` | `(b) -> i64` | Unmaps via `vm.free`, zeroes header; idempotent on empty header. |
| `reset` | `(b) -> i64` | Zeroes `len`, preserves mapping and capacity. |
| `len`, `capacity`, `data`, `element_bytes`, `mapped_bytes` | `(b) -> usize` | Null-safe getters returning `0` for null. |
| `ensure_capacity` | `(b, required_elements) -> i64` | No-op when `required <= capacity`. Otherwise grows with `growth.next_capacity` and resizes via `vm.remap` (or `vm.alloc_rw` on first map). Rejects `required > U64_MAX / element_bytes` and page-round overflow with `ERR_OVERFLOW`; mapping/remap failure returns `ERR_OOM` without changing existing header fields or bytes. |
| `append` | `(b, src, count_elements) -> i64` | Overflow-checked `len + count`, grows, copies `count * element_bytes` via `mem.copy`, then commits `len`. |
| `resize` | `(b, new_len) -> i64` | Grows or shrinks, zeroing newly exposed elements even after reset. |
| `truncate` | `(b, new_len) -> i64` | Rejects `new_len > len` with `ERR_RANGE`. |
| `get` | `(b, index, dst) -> i64` | Copies one element out; rejects `index >= len`. |
| `put` | `(b, index, src) -> i64` | Copies one element in at an existing index; rejects `index >= len`. |
| `remove` | `(b, index) -> i64` | Shifts trailing elements down via `mem.move`, decrements `len`; rejects `index >= len`. |

Every routine carries a portable 6-ABI contract and `// hydro: function`
annotation. Importing emits 0 bytes.

### Emissions

```asm
import "std/alloc/buffer_vm.asm" as vb
import "std/alloc/growth.asm" as growth
import "std/mem.asm" as mem
import "std/os/vm.asm" as vm

org 0x400000
emit vb.text
emit growth.text
emit mem.text      // std/mem.asm
emit vm.text       // std/os/vm.asm
// Win64 only: align 8; emit vm.iat; align 4; emit vm.idt; align 8; emit vm.rdata
```

`layout.asm` is L0 and emits 0 bytes. `growth.asm` has no imports and emits only
`growth.text`.

## Compiler storage and measurements

Sapphire uses the same growth policy in `src/storage.asm`, with small arrays
pooled in the compiler arena and larger mappings linked into the compilation's
slab list. The compiler's OS seam supports both hosted VM and Ruby capabilities.
Keep indices, not pointers, across growth. Expressions remain in nonmoving bump
storage. For reusable fixed-size objects use `std/alloc/slab.asm`; for marks,
restore and bulk release use `std/alloc/arena_vm.asm`. Restoring a mark does not
promise to discard resident pages.

From the repository root on Linux:

```sh
python3 tools/bench_selfhost.py -n 11 ./sapphire
python3 tools/bench_selfhost.py -n 11 -t aapcs64 ./sapphire
# Separate, untimed profiling on x86-64 with Python-enabled GDB:
gdb -nx -batch-silent -ex 'source tools/profile_selfhost.py'
SAPPHIRE_FORCE_COPY=1 gdb -nx -batch-silent -ex 'source tools/profile_selfhost.py'
```

The benchmark also accepts multiple compilers, interleaves full builds, and
compares all bytes after timing. RSS is the Linux high-water mark for the
single compiler process. Minor faults help distinguish huge-page availability
from changes in compiler work. The profiler builds a matching symbol map,
checks bootstrap identity, and reports logical array capacity, growth requests,
bytes copied by the compiler, retired capacity, live payload and process RSS.
Capacity excludes mapping headers and page rounding. Forced-copy mode simulates
failed remaps in the profiled process; it changes no production code.

## Verification

`tests/test_std_buffer_vm.sh` (registered as `test-std-buffer-vm` in
`tools/run_suites.py`) verifies:

- 0-byte import across all 6 ABIs for layout/growth/buffer_vm.
- Standalone `growth.text` emission on `sysv_x64` and `aapcs64`, no imports.
- Direct 6-ABI `--check-unemitted --std-pin --pin-safe --lint --fmt` clean.
- Combined emitted 6-ABI contract/pin-safety proof.
- Native dual-arch Linux runtime (`sysv_x64` + `aapcs64`) growth vectors,
  overflow fallbacks, page-aligned mapping invariants, remap growth preserving
  bytes across a page boundary, strided 4-byte elements, range/null negatives,
  state-preserving overflow rejection, and idempotent destroy.

Run with `bash tests/test_std_buffer_vm.sh`.
