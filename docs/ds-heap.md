# `std/ds/heap.asm` — Caller-Backed Binary Min-Heaps

Edit `std/ds/heap.hydro`; `std/ds/heap.asm` is its reproducible Hydro output.
Layer 1, freestanding, zero globals, zero allocation, 0 bytes emitted on import.
Portable across all 6 ABIs (`sysv_x64`, `win64_x64`, `darwin_x64`, `aapcs64`,
`win64_a64`, `darwin_a64`), pin-safe, and `--no-simd` compatible.

The module has three code regions. `text` and `indexed` are self-contained; `stable`
uses the shared sift/lookup/heapify engine in `indexed`, so stable callers emit both
`heap.indexed` and `heap.stable`.

| Region | Type | Purpose |
| --- | --- | --- |
| `text` | `MinHeap` | `(key: u64, value: u64)` heap with `push`, `pop`, `peek`, `remove_at` |
| `indexed` | `IndexedHeap` | `(key: u64, id: u32)` heap with optional `pos_map`, O(log N) updates/removal by handle, and the shared engine |
| `stable` | `StableIndexedHeap` | opt-in stable ordering over the shared indexed-heap engine, with caller-owned tie memory |

The existing `MinHeap` and `IndexedHeap` layouts, APIs, and key-only fast-path
semantics are unchanged.

### Output buffer preconditions

All output buffers (`out_item` for `peek`/`pop`/`remove_at`; `out_key`/`out_id` for
`indexed_pop`/`indexed_peek`/`stable_pop`/`stable_peek`) must point to caller memory
disjoint from the heap struct, `items`/`entries`, `pos_map`, and `order` arrays, and
must not overlap each other. Aliasing live heap storage or overlapping output
buffers is undefined. Null output pointers are permitted where the routine allows
skipping that output.

## `IndexedHeap` (existing API)

```text
struct IndexedHeap, layout=c   // 32 bytes
	entries: u64   // *HeapEntry[cap]
	pos_map: u64   // optional *u32[cap] (0 if unused)
	cap:     u32
	len:     u32
	pos_cap: u32
	_pad:    u32
```

`indexed_init`, `indexed_push`, `indexed_pop`, `indexed_peek`, `decrease_key`,
`indexed_increase_key`, `indexed_remove`, `indexed_heapify`, `indexed_len`, and
`indexed_clear` keep their original contracts. `decrease_key`/`indexed_remove`
require a non-null `pos_map`; `indexed_push`/`indexed_pop`/`indexed_peek` also
work without one.

- Handle operations (`decrease_key`, `indexed_increase_key`, `indexed_remove`)
  validate `pos_map[id] < len` **and** `entries[pos_map[id]].id == id`. Stale or
  corrupt mappings are rejected with no mutation.
- `indexed_heapify` rebuilds the optional position map from the live entries.
  With a map, validation and reconstruction take O(capacity) time and use the
  reserved `_pad` field in the caller-supplied `HeapEntry[cap]` as scratch.
  Callers may heapify again after editing keys. Duplicate or invalid IDs leave
  the old map, keys, IDs and length unchanged. Without a map, heapify is O(len).

## Stable indexed heap (opt-in)

Use `StableIndexedHeap` when equal keys must come out in a deterministic order.
It mirrors the first 32 bytes of `IndexedHeap` and adds two fields:

```text
struct StableIndexedHeap, layout=c   // 48 bytes
	entries:  u64   // +0  *HeapEntry[cap]
	pos_map:  u64   // +8  optional *u32[pos_cap] (0 if unused)
	cap:      u32   // +16 max entries (1..0xFFFFFFFE)
	len:      u32   // +20 current entries
	pos_cap:  u32   // +24 cap when pos_map != 0, else 0
	_pad:     u32   // +28
	order:    u64   // +32 caller-owned *u64[cap], parallel to entries slots
	next_seq: u64   // +40 next automatic insertion sequence (U64_MAX = exhausted)
end

struct StableHeapConfig, layout=c   // 32 bytes, 4 fields fits every ABI
	entries: u64   // +0
	pos_map: u64   // +8
	order:   u64   // +16 required
	cap:     u32   // +24
	_pad:    u32   // +28
end
```

All storage is caller-owned: `entries[cap]`, optional `pos_map[pos_cap]`, and
`order[cap]`. `order` holds one `u64` tie value per heap slot and is kept in
sync with `entries` as the heap sifts. It is **not** indexed by item `id`.

### Ordering rule

Entries are compared lexicographically by:

1. `key` (unsigned, smaller is higher priority),
2. `order` (unsigned, smaller is higher priority),
3. `id` (unsigned, smaller is higher priority; deterministic fallback when
   two entries have the same key and explicit tie).

`stable_init(h, cfg)` validates non-null `h`, `cfg`, `entries`, and `order`,
requires `1 <= cap <= 0xFFFFFFFE`, initializes `pos_map` to `NONE` when present,
and sets `len = 0`, `next_seq = 0`. On failure it returns `false` without
modifying the heap.

### API and tie semantics

- `stable_push(h, key, id)` — automatic stable insertion order. On success it
  assigns `order = h.next_seq`, increments `next_seq`, and inserts the entry.
  It fails without mutating the heap if the heap is full, `pos_map` is present
  and `id` is out of range or already live, or `next_seq == 0xFFFFFFFFFFFFFFFF`.
  The first automatic push after `stable_init`/`stable_clear` uses order `0`.
- `stable_push_tie(h, key, id, tie)` — caller-supplied tie-break. Stores `tie`
  verbatim as the entry's `order`; does not change `next_seq`. Any `u64` tie is
  valid, including `0xFFFFFFFFFFFFFFFF`. Capacity/id validation matches
  `stable_push`; failure leaves the heap unchanged.
- `stable_pop(h, out_key, out_id)` / `stable_peek(h, out_key, out_id)` — return
  the minimum `(key, order, id)` entry. Either output pointer may be null, but
  non-null outputs must be disjoint from live heap storage and each other.
- `stable_decrease_key(h, id, new_key)` — accepts `new_key <= old_key` (equal is
  allowed) and sifts up. The entry's `order` is **unchanged** by an update.
- `stable_increase_key(h, id, new_key)` — accepts `new_key >= old_key` (equal is
  allowed) and sifts down. The entry's `order` is **unchanged** by an update.
- `stable_remove(h, id)` — removes by handle and returns `(removed_key, ok)`.
  Requires `pos_map`. Remaining entries keep their original `order` values.
- Handle validation for stable update/removal matches the indexed heap:
  `pos_map[id] < len` and `entries[pos_map[id]].id == id` are both required;
  stale or corrupt mappings fail without mutation.
- Remove/reinsert semantics: after `stable_remove(h, id)`, pushing the same `id`
  again with `stable_push` assigns a **new** `next_seq` value, so it queues
  behind all still-live entries with equal keys (and behind entries with smaller
  keys). Reinserting via `stable_push_tie` uses the caller's supplied tie.
- `stable_heapify(h)` uses the same validated map rebuild as `indexed_heapify`
  and caller-populated `order[0..len-1]` values. Rejection preserves the order
  array and sequence counter. On success, for non-empty heaps it advances
  `next_seq` to `max(next_seq, max_order + 1)`; if any existing order is
  `0xFFFFFFFFFFFFFFFF`, `next_seq` becomes `0xFFFFFFFFFFFFFFFF` (exhausted).
  Empty heaps leave `next_seq` unchanged. It never lowers `next_seq` and does
  not rewrite `order`.
- `stable_clear(h)` — clears `len`, resets `next_seq = 0`, and clears `pos_map`
  entries for live handles (if `pos_map` is present). The next automatic push
  starts again at order `0`.
- `stable_len(h)` — returns `len` (0 for a null heap).

### Overflow and failure behavior

- **Capacity overflow:** `stable_push` / `stable_push_tie` return `false` with no
  heap mutation when `len == cap`.
- **Sequence exhaustion:** automatic `stable_push` treats
  `next_seq == 0xFFFFFFFFFFFFFFFF` as exhausted and returns `false` with no
  mutation. This preserves the strict insertion-order guarantee instead of
  wrapping. Explicit `stable_push_tie` remains available with any tie value.
- **Invalid handles:** `stable_remove`, `stable_decrease_key`, and
  `stable_increase_key` return `false` (or `(0, false)`) for a null heap,
  missing `pos_map`, out-of-range `id`, `id` not currently live, or a stale
  `pos_map[id]` whose entry id does not match `id`.
- **Invalid key direction:** `stable_decrease_key` rejects `new_key > old_key`;
  `stable_increase_key` rejects `new_key < old_key`.
- **Null/invalid init:** `stable_init` returns `false` without writing `h` when
  arguments are null, `order` is null, or `cap` is 0 or `> 0xFFFFFFFE`.

## Example

```asm
import "std/ds/heap.asm" as heap

emit heap.indexed
emit heap.stable

// Caller-owned storage:
//   entries: heap.HeapEntry[cap]
//   pos_map: u32[cap]
//   order:   u64[cap]
//   cfg:     heap.StableHeapConfig

addr.near @a0, h
addr.near @a1, cfg
invoke heap.stable_init

// Automatic stable order: equal keys pop in push order.
addr.near @a0, h
a1 = 10
a2 = 7
invoke heap.stable_push

// Caller-supplied tie-break (e.g. secondary route cost or explicit priority).
addr.near @a0, h
a1 = 10
a2 = 8
a3 = 5
invoke heap.stable_push_tie

// Update / remove by handle requires pos_map.
addr.near @a0, h
a1 = 8
a2 = 3
invoke heap.stable_decrease_key
```
