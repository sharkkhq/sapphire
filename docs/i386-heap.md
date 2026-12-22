# `std/i386/heap.asm` — 32-bit Caller-Backed Stable IndexedHeap

Layer 1-style, freestanding, zero globals, zero allocation, **0 bytes emitted on
import**. It targets `sysv_x86` (Linux i386 PIC ELF shared objects) and
`win32_x86` (Windows i386 COFF DLLs) with the same source, same `stable_*`
public names, and the same struct layout on both ABIs.

The module contains one code region, `stable`, emitted by the caller:

```asm
import "std/i386/heap.asm" as heap

emit heap.stable
```

Importing the module without `emit` produces no bytes. Code uses only relative
calls and no absolute data references, so the ELF32 object has no relocations
and links with `-Wl,-z,text,-z,defs`. Windows symbols follow cdecl (caller cleans
the stack; functions return with `ret`). The caller may load the resulting
shared object or DLL dynamically (`dlopen`/`LoadLibraryA` + `GetProcAddress`).

## Caller-owned layouts (32-bit pointers, u64 keys/ties, u32 IDs)

```text
struct HeapEntry, layout=c          // 16 bytes
	key:  u64      // +0  unsigned priority key (smaller wins)
	id:   u32      // +8  caller identifier
	_pad: u32      // +12 reserved scratch; may change even on rejected stable_heapify

struct StableIndexedHeap, layout=c  // 40 bytes on both i386 targets
	entries:  ptr  // +0  *HeapEntry[cap]
	pos_map:  ptr  // +4  optional *u32[cap] (0 if unused)
	cap:      u32  // +8  max entries (>=1; all array byte spans must fit 32-bit pointers)
	len:      u32  // +12 current entries
	pos_cap:  u32  // +16 cap when pos_map != 0, else 0
	_pad:     u32  // +20
	order:    ptr  // +24 required *u64[cap], parallel to entries slots
	_reserved: u32 // +28 explicit alignment padding; do not omit in C
	next_seq: u64  // +32 next automatic insertion sequence (U64_MAX = exhausted)

struct StableHeapConfig, layout=c   // 20 bytes on both i386 targets
	entries: ptr   // +0
	pos_map: ptr   // +4
	order:   ptr   // +8  required
	cap:     u32   // +12
	_pad:    u32   // +16
```

`entries`, `pos_map`, and `order` are all caller-owned and 32-bit pointers.
`order` holds one `u64` tie/sequence value per heap slot; it is **not** indexed
by item `id`. The explicit `_reserved` word keeps every field at the same offset
on `sysv_x86` (where `u64` natural alignment is 4) and `win32_x86` (where it is
8), so the C declaration is identical on both targets and `sizeof` is 40.

### Ordering rule

Entries compare lexicographically by **unsigned** values:

1. `key` (`u64`, smaller wins),
2. `order` (`u64`, smaller wins),
3. `id` (`u32`, deterministic fallback when both key and tie are equal).

## Compatible C out-pointer shapes

i386 C has no register return that can carry both a `u64` key and a `bool` for
`stable_remove`, so the public 32-bit C shapes use explicit out-pointers for
64-bit results. `stable_pop`/`stable_peek` keep their out-pointer shape and
allow either out-pointer to be null independently. `stable_remove` writes the
removed key through `out_key` (which may be null) and returns the boolean;
on failure `out_key` is left untouched. `stable_pop`/`stable_peek` also leave
non-null outputs untouched on failure.

```c
typedef unsigned int u32;
typedef unsigned long long u64;

typedef struct HeapEntry {
    u64 key;   /* +0  */
    u32 id;    /* +8  */
    u32 _pad;  /* +12 reserved scratch; may change on rejected heapify */
} HeapEntry;   /* sizeof == 16 */

typedef struct StableIndexedHeap {
    HeapEntry *entries; /* +0  */
    u32 *pos_map;       /* +4  */
    u32 cap;            /* +8  */
    u32 len;            /* +12 */
    u32 pos_cap;        /* +16 */
    u32 _pad;           /* +20 */
    u64 *order;         /* +24 */
    u32 _reserved;      /* +28 keeps next_seq at +32 on both targets */
    u64 next_seq;       /* +32 */
} StableIndexedHeap;    /* sizeof == 40 */

typedef struct StableHeapConfig {
    HeapEntry *entries; /* +0  */
    u32 *pos_map;       /* +4  */
    u64 *order;         /* +8  */
    u32 cap;            /* +12 */
    u32 _pad;           /* +16 */
} StableHeapConfig;     /* sizeof == 20 */

int      stable_init(StableIndexedHeap *h, const StableHeapConfig *cfg);
int      stable_push(StableIndexedHeap *h, u64 key, u32 id);
int      stable_push_tie(StableIndexedHeap *h, u64 key, u32 id, u64 tie);
int      stable_pop(StableIndexedHeap *h, u64 *out_key, u32 *out_id);
int      stable_peek(const StableIndexedHeap *h, u64 *out_key, u32 *out_id);
int      stable_decrease_key(StableIndexedHeap *h, u32 id, u64 new_key);
int      stable_increase_key(StableIndexedHeap *h, u32 id, u64 new_key);
int      stable_remove(StableIndexedHeap *h, u32 id, u64 *out_key);
int      stable_heapify(StableIndexedHeap *h);
void     stable_clear(StableIndexedHeap *h);
u32      stable_len(const StableIndexedHeap *h);
```

All boolean results are `int` `0`/`1` in `eax`. `u64` value arguments are passed
as two 32-bit stack words (low word at the lower address); GCC/Clang i686 SysV
and i686 Windows MSVC place them at those offsets for these prototypes. Both
targets preserve `ebx`, `ebp`, `edi`, and `esi`; `eax`, `ecx`, `edx` are volatile.

**Output-buffer precondition.** Non-null `out_key`/`out_id` (and `out_key` for
`stable_remove`) must point to caller memory disjoint from the heap struct,
`entries`, `pos_map`, and `order`, and must not overlap each other. Aliasing
live heap storage or overlapping output buffers is undefined.

For Windows, `sapphire export --def` produces plain names (`stable_init`, …) in
the `.def`; COFF object decoration adds the leading underscore (`_stable_init`)
at link time. `GetProcAddress` finds the plain exported names.

## Semantics and failure behavior

- `stable_init(h, cfg)` validates `h`, `cfg`, non-null `entries`, non-null
  `order`, `cap >= 1`, and ILP32 pointer-arithmetic representability for every
  caller-owned array span **before any mutation**: the byte-count multiplication
  `cap * element_size` must fit in 32 bits for entries (`16` bytes), ties/order
  (`8` bytes), and the optional `pos_map` (`4` bytes), **and** the one-past-end
  pointer addition `base + byte_count` must not wrap the 32-bit address space
  for each present base pointer. There is no fixed capacity ceiling; the
  accepted `cap` is derived from the actual base pointers and element sizes
  (for example, entries limit `cap` to `0x0FFFFFFF` by multiplication and often
  less near the top of the address space). It initializes `pos_map` to `NONE`
  (`0xFFFFFFFF`) when present and sets `len = 0`, `next_seq = 0`. On failure it
  returns false without modifying `h` or filling `pos_map`.
- `stable_push(h, key, id)` assigns `order = h->next_seq`, increments
  `next_seq` (with carry across the two 32-bit halves), and inserts the entry.
  It fails without mutation when the heap is full, `pos_map` is present and
  `id` is out of range or already live, or `next_seq == 0xFFFFFFFFFFFFFFFF`.
  The first automatic push after `stable_init`/`stable_clear` uses order 0.
- `stable_push_tie(h, key, id, tie)` stores the caller's `u64` tie verbatim and
  does **not** change `next_seq`. Any tie value, including
  `0xFFFFFFFFFFFFFFFF`, is valid.
- `stable_pop` / `stable_peek` return the minimum `(key, order, id)` entry.
  Either output pointer may be null.
- `stable_decrease_key(h, id, new_key)` accepts `new_key <= old_key` (equal is
  allowed) and sifts up; `stable_increase_key` accepts `new_key >= old_key`
  (equal is allowed) and sifts down. Both preserve the entry's `order`.
  Wrong-direction updates and invalid handles return false without mutation.
- `stable_remove(h, id, out_key)` requires `pos_map`; on success it removes the
  entry, writes the removed key to non-null `out_key`, and returns true.
  Remaining entries keep their original orders. Re-pushing a removed `id` with
  automatic `stable_push` gets a fresh `next_seq`, queueing behind equal-key
  live entries.
- Handle operations validate `pos_map[id] < len` **and**
  `entries[pos_map[id]].id == id`; stale or corrupt mappings are rejected
  without mutation.
- `stable_heapify(h)` rebuilds the optional `pos_map` from `entries[0..len-1]`
  transactionally using `HeapEntry._pad` as scratch. Duplicate IDs, IDs
  `>= cap`, `len > cap`, `pos_cap != cap`, or null `entries`/`order` reject
  without changing keys, IDs, `order`, `len`, `next_seq`, or `pos_map`.
  **Explicit scratch exception:** `HeapEntry._pad` is reserved scratch and may
  be modified even when `stable_heapify` rejects (it stages candidate positions
  there before committing); callers must not store live data in `_pad` or
  expect it to be preserved across a rejected heapify. On success, non-empty
  heaps advance `next_seq` to `max(next_seq, max_order + 1)`; if any order is
  `U64_MAX`, `next_seq` becomes `U64_MAX` (exhausted) rather than wrapping.
  Empty heaps leave `next_seq` unchanged. Caller-populated `order[0..len-1]`
  values are not rewritten.
- `stable_clear(h)` resets `len = 0`, `next_seq = 0`, and marks live handles in
  `pos_map` as `NONE` when a map is present.
- `stable_len(h)` returns `len`, or 0 for a null heap.

### Overflow and no-silent-overflow guarantees

- Initialization span overflow: `stable_init` rejects capacities whose entries,
  ties/order, or optional `pos_map` byte multiplication overflows 32 bits or
  whose `base + byte_count` pointer addition wraps, before mutating `h`.
- Capacity overflow: `stable_push`/`stable_push_tie` fail unchanged when
  `len == cap`.
- Sequence exhaustion: automatic `stable_push` fails unchanged at
  `next_seq == 0xFFFFFFFFFFFFFFFF`; explicit `stable_push_tie` remains usable.
- `stable_heapify` saturates `next_seq` at `U64_MAX` instead of wrapping, so a
  subsequent automatic push fails rather than colliding with an earlier order.
- `pos_map` absent: `push`/`push_tie`/`pop`/`peek`/`heapify`/`clear`/`len` work;
  handle operations (`remove`, `decrease_key`, `increase_key`) fail because
  they require `pos_map`.

## Building and loading

```sh
# Linux i386 PIC ELF shared object (no relocations; loaded with dlopen)
./sapphire export -t sysv_x86 \
  "std/i386/heap.asm::stable_init,stable_push,stable_push_tie,stable_pop,stable_peek,stable_decrease_key,stable_increase_key,stable_remove,stable_heapify,stable_clear,stable_len" \
  -o heap_linux.o
gcc -m32 -shared -nostdlib -Wl,-z,text,-z,defs heap_linux.o -o libi386heap.so

# Win32 COFF cdecl DLL (plain .def exports; loaded with LoadLibraryA/GetProcAddress)
./sapphire export -t win32_x86 --def i386heap.def \
  "std/i386/heap.asm::stable_init,stable_push,stable_push_tie,stable_pop,stable_peek,stable_decrease_key,stable_increase_key,stable_remove,stable_heapify,stable_clear,stable_len" \
  -o heap_win.obj
lld-link /dll /machine:x86 /noentry /def:i386heap.def /out:i386heap.dll heap_win.obj
```

## Tests

```sh
bash tests/test_i386_heap.sh
```

`tests/test_i386_heap.sh` checks zero-byte import, 15/15 proven contracts plus
lint/format on both targets, PIC-clean ELF32 linking, Windows COFF plain
exports, and runs the differential C caller in
`tests/fixtures/i386/heap/differential.c` against a reference model:
deterministic stable FIFO, explicit ties, 64-bit key/tie ordering, updates,
removal/reinsert, capacity/sequence overflow, init byte-span/end-of-span
negative regression vectors, transactional heapify rejections (explicitly
excluding the documented `_pad` scratch exception), `pos_map`-less operation,
stale maps, clear, null out-pointers, plus 700 randomized operations. On Linux
it runs through `dlopen`. On Windows the PE32 executable is built but Wine is
**not** auto-run; set `SAPPHIRE_TEST_WINE=1` to run it explicitly under Wine.

## Native verification

Run `bash tests/test_i386_heap.sh` for the module checks and Linux C caller.
`bash tests/windows/stage.sh` builds the Win32 DLL and caller under
`build/windows/i386-heap/`. Copy the entire `build/windows` directory to
Windows and run `run.ps1` from there to exercise the native suite.
