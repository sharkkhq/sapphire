/* tests/fixtures/i386/heap/heap.h — C shapes for std/i386/heap.asm */
#ifndef SAPPHIRE_I386_HEAP_FIXTURE_H
#define SAPPHIRE_I386_HEAP_FIXTURE_H

typedef unsigned int u32;
typedef unsigned long long u64;

typedef struct HeapEntry {
	u64 key;   /* +0  */
	u32 id;    /* +8  */
	u32 _pad;  /* +12 reserved scratch for transactional heapify;
	            * may change even when stable_heapify rejects */
} HeapEntry;

/* Every field offset matches on sysv_x86 (u64 align 4) and win32_x86
 * (u64 align 8): _reserved keeps next_seq at +32. sizeof is 40 on both. */
typedef struct StableIndexedHeap {
	HeapEntry *entries; /* +0  */
	u32 *pos_map;       /* +4  optional *u32[cap] */
	u32 cap;            /* +8  */
	u32 len;            /* +12 */
	u32 pos_cap;        /* +16 */
	u32 _pad;           /* +20 */
	u64 *order;         /* +24 parallel tie/order slots */
	u32 _reserved;      /* +28 */
	u64 next_seq;       /* +32 */
} StableIndexedHeap;

typedef struct StableHeapConfig {
	HeapEntry *entries; /* +0  */
	u32 *pos_map;       /* +4  optional */
	u64 *order;         /* +8  required */
	u32 cap;            /* +12 */
	u32 _pad;           /* +16 */
} StableHeapConfig;

typedef int (*stable_init_fn)(StableIndexedHeap *h, const StableHeapConfig *cfg);
typedef int (*stable_push_fn)(StableIndexedHeap *h, u64 key, u32 id);
typedef int (*stable_push_tie_fn)(StableIndexedHeap *h, u64 key, u32 id, u64 tie);
typedef int (*stable_pop_fn)(StableIndexedHeap *h, u64 *out_key, u32 *out_id);
typedef int (*stable_peek_fn)(const StableIndexedHeap *h, u64 *out_key, u32 *out_id);
typedef int (*stable_decrease_key_fn)(StableIndexedHeap *h, u32 id, u64 new_key);
typedef int (*stable_increase_key_fn)(StableIndexedHeap *h, u32 id, u64 new_key);
typedef int (*stable_remove_fn)(StableIndexedHeap *h, u32 id, u64 *out_key);
typedef int (*stable_heapify_fn)(StableIndexedHeap *h);
typedef void (*stable_clear_fn)(StableIndexedHeap *h);
typedef u32 (*stable_len_fn)(const StableIndexedHeap *h);

#endif
