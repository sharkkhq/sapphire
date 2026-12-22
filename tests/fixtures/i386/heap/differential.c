/* tests/fixtures/i386/heap/differential.c
 * Runtime C caller + reference model for std/i386/heap.asm.
 * Compiled for Linux i386 (dlopen) and Win32 PE (LoadLibraryA/GetProcAddress).
 */
#include "heap.h"  /* generated for this target by sapphire export */
typedef uint32_t u32;
typedef uint64_t u64;

#ifdef _WIN32
__declspec(dllimport) void *__stdcall LoadLibraryA(const char *name);
__declspec(dllimport) void *__stdcall GetProcAddress(void *module, const char *name);
__declspec(dllimport) void __stdcall ExitProcess(unsigned code);

void *memset(void *dst, int value, unsigned count) {
	unsigned char *p = (unsigned char *)dst;
	while (count--) *p++ = (unsigned char)value;
	return dst;
}
void *memcpy(void *dst, const void *src, unsigned count) {
	unsigned char *d = (unsigned char *)dst;
	const unsigned char *s = (const unsigned char *)src;
	while (count--) *d++ = *s++;
	return dst;
}
#else
#include <dlfcn.h>
#endif

#define U64_MAX 0xFFFFFFFFFFFFFFFFULL
#define NONE 0xFFFFFFFFU
#define CAP 16

typedef struct Api {
	__typeof__(&stable_init) stable_init;
	__typeof__(&stable_push) stable_push;
	__typeof__(&stable_push_tie) stable_push_tie;
	__typeof__(&stable_pop) stable_pop;
	__typeof__(&stable_peek) stable_peek;
	__typeof__(&stable_decrease_key) stable_decrease_key;
	__typeof__(&stable_increase_key) stable_increase_key;
	__typeof__(&stable_remove) stable_remove;
	__typeof__(&stable_heapify) stable_heapify;
	__typeof__(&stable_clear) stable_clear;
	__typeof__(&stable_len) stable_len;
} Api;

static Api api;

static void zero_bytes(void *dst, unsigned count) {
	unsigned char *p = (unsigned char *)dst;
	while (count--) *p++ = 0;
}

#ifdef _WIN32
#define LOAD_LIBRARY(path) ((void *)LoadLibraryA(path))
#define LOAD_SYMBOL(module, name) GetProcAddress(module, name)
#else
#define LOAD_LIBRARY(path) dlopen(path, RTLD_NOW)
#define LOAD_SYMBOL(module, name) dlsym(module, name)
#endif

static int load_api(const char *path) {
	void *module = LOAD_LIBRARY(path);
	if (!module) return 0;
	api.stable_init = (__typeof__(&stable_init))LOAD_SYMBOL(module, "stable_init");
	api.stable_push = (__typeof__(&stable_push))LOAD_SYMBOL(module, "stable_push");
	api.stable_push_tie = (__typeof__(&stable_push_tie))LOAD_SYMBOL(module, "stable_push_tie");
	api.stable_pop = (__typeof__(&stable_pop))LOAD_SYMBOL(module, "stable_pop");
	api.stable_peek = (__typeof__(&stable_peek))LOAD_SYMBOL(module, "stable_peek");
	api.stable_decrease_key =
		(__typeof__(&stable_decrease_key))LOAD_SYMBOL(module, "stable_decrease_key");
	api.stable_increase_key =
		(__typeof__(&stable_increase_key))LOAD_SYMBOL(module, "stable_increase_key");
	api.stable_remove = (__typeof__(&stable_remove))LOAD_SYMBOL(module, "stable_remove");
	api.stable_heapify = (__typeof__(&stable_heapify))LOAD_SYMBOL(module, "stable_heapify");
	api.stable_clear = (__typeof__(&stable_clear))LOAD_SYMBOL(module, "stable_clear");
	api.stable_len = (__typeof__(&stable_len))LOAD_SYMBOL(module, "stable_len");
	if (!api.stable_init || !api.stable_push || !api.stable_push_tie ||
		!api.stable_pop || !api.stable_peek || !api.stable_decrease_key ||
		!api.stable_increase_key || !api.stable_remove || !api.stable_heapify ||
		!api.stable_clear || !api.stable_len)
		return 0;
	if (LOAD_SYMBOL(module, "_stable_init") != 0) return 0;
	return 1;
}

/* ---- reference model ---------------------------------------------------- */

typedef struct ModelEntry {
	int live;
	u64 key;
	u64 order;
} ModelEntry;

typedef struct Model {
	ModelEntry e[CAP];
	u32 count;
	u64 next_seq;
} Model;

static int key_less(u64 ka, u64 oa, u32 ia, u64 kb, u64 ob, u32 ib) {
	if (ka != kb) return ka < kb;
	if (oa != ob) return oa < ob;
	return ia < ib;
}

static void m_clear(Model *m) {
	u32 i;
	for (i = 0; i < CAP; i++) {
		m->e[i].live = 0;
		m->e[i].key = 0;
		m->e[i].order = 0;
	}
	m->count = 0;
	m->next_seq = 0;
}

static int m_push(Model *m, u64 key, u32 id) {
	if (id >= CAP || m->e[id].live || m->count >= CAP || m->next_seq == U64_MAX)
		return 0;
	m->e[id].live = 1;
	m->e[id].key = key;
	m->e[id].order = m->next_seq;
	m->next_seq++;
	m->count++;
	return 1;
}

static int m_push_tie(Model *m, u64 key, u32 id, u64 tie) {
	if (id >= CAP || m->e[id].live || m->count >= CAP) return 0;
	m->e[id].live = 1;
	m->e[id].key = key;
	m->e[id].order = tie;
	m->count++;
	return 1;
}

static int m_min(Model *m) {
	int best = -1;
	u32 id;
	for (id = 0; id < CAP; id++) {
		if (!m->e[id].live) continue;
		if (best < 0 ||
			key_less(m->e[id].key, m->e[id].order, id,
					 m->e[best].key, m->e[best].order, (u32)best))
			best = (int)id;
	}
	return best;
}

static int m_peek(Model *m, u64 *key, u32 *id) {
	int best = m_min(m);
	if (best < 0) return 0;
	if (key) *key = m->e[best].key;
	if (id) *id = (u32)best;
	return 1;
}

static int m_pop(Model *m, u64 *key, u32 *id) {
	int best = m_min(m);
	if (best < 0) return 0;
	if (key) *key = m->e[best].key;
	if (id) *id = (u32)best;
	m->e[best].live = 0;
	m->count--;
	return 1;
}

static int m_remove(Model *m, u32 id, u64 *key) {
	if (id >= CAP || !m->e[id].live) return 0;
	if (key) *key = m->e[id].key;
	m->e[id].live = 0;
	m->count--;
	return 1;
}

static int m_decrease(Model *m, u32 id, u64 new_key) {
	if (id >= CAP || !m->e[id].live) return 0;
	if (new_key > m->e[id].key) return 0;
	m->e[id].key = new_key;
	return 1;
}

static int m_increase(Model *m, u32 id, u64 new_key) {
	if (id >= CAP || !m->e[id].live) return 0;
	if (new_key < m->e[id].key) return 0;
	m->e[id].key = new_key;
	return 1;
}

/* ---- caller-owned state and invariant checker --------------------------- */

typedef struct State {
	HeapEntry entries[CAP];
	u32 pos_map[CAP];
	u64 order[CAP];
	StableIndexedHeap heap;
	StableHeapConfig cfg;
	int use_pmap;
	u32 cap;
} State;

static int state_init(State *s, u32 cap, int use_pmap) {
	unsigned i;
	zero_bytes(s, sizeof(*s));
	s->use_pmap = use_pmap;
	s->cap = cap;
	s->cfg.entries = &s->entries[0];
	s->cfg.pos_map = use_pmap ? &s->pos_map[0] : (u32 *)0;
	s->cfg.order = &s->order[0];
	s->cfg.cap = cap;
	s->cfg._pad = 0;
	for (i = 0; i < CAP; i++) {
		s->pos_map[i] = 0xDEADBEEFu;
		s->order[i] = 0x1122334455667788ULL;
	}
	return api.stable_init(&s->heap, &s->cfg);
}

static int check_state(State *s, Model *m) {
	StableIndexedHeap *h = &s->heap;
	unsigned i, id, parent;
	u32 seen[CAP];
	unsigned seen_count = 0;
	if (h->len != m->count) return 1;
	if (h->cap != s->cap) return 2;
	if (h->next_seq != m->next_seq) return 3;
	if (h->entries != &s->entries[0]) return 4;
	if (h->order != &s->order[0]) return 5;
	if (s->use_pmap) {
		if (h->pos_map != &s->pos_map[0]) return 6;
		if (h->pos_cap != s->cap) return 7;
	} else {
		if (h->pos_map != (u32 *)0 || h->pos_cap != 0) return 8;
	}
	for (i = 0; i < CAP; i++) seen[i] = 0;
	if (h->len > CAP) return 9;
	for (i = 0; i < h->len; i++) {
		id = s->entries[i].id;
		if (id >= s->cap) return 10;
		if (!m->e[id].live) return 11;
		if (s->entries[i].key != m->e[id].key) return 12;
		if (s->order[i] != m->e[id].order) return 13;
		if (seen[id]) return 14;
		seen[id] = 1;
		seen_count++;
		if (s->use_pmap && s->pos_map[id] != i) return 15;
		if (i > 0) {
			parent = (i - 1) / 2;
			if (key_less(s->entries[i].key, s->order[i], id,
						 s->entries[parent].key, s->order[parent],
						 s->entries[parent].id))
				return 16;
		}
	}
	if (seen_count != m->count) return 17;
	if (s->use_pmap) {
		for (id = 0; id < s->cap; id++) {
			if (m->e[id].live) {
				if (!seen[id]) return 18;
			} else if (s->pos_map[id] != NONE) {
				return 19;
			}
		}
	}
	return 0;
}

/* ---- deterministic and randomized tests --------------------------------- */

static const u64 key_pool[] = {
	0ULL,
	1ULL,
	2ULL,
	3ULL,
	4ULL,
	5ULL,
	7ULL,
	0x00000000FFFFFFFFULL,
	0x0000000100000000ULL,
	0x0000000100000001ULL,
	0x123456789ABCDEF0ULL,
	0x7FFFFFFFFFFFFFFFULL,
	0x8000000000000000ULL,
	0xFFFFFFFF00000000ULL,
	0xFFFFFFFFFFFFFFFEULL,
	0xFFFFFFFFFFFFFFFFULL,
};
#define KEY_POOL_N (sizeof(key_pool) / sizeof(key_pool[0]))

static u64 rng_state = 0x123456789ABCDEF0ULL;

static u32 rnd(u32 limit) {
	rng_state ^= rng_state << 13;
	rng_state ^= rng_state >> 7;
	rng_state ^= rng_state << 17;
	return (u32)(rng_state % (u64)limit);
}

static int test_layout_and_loader(void) {
	StableIndexedHeap h;
	StableHeapConfig c;
	HeapEntry e;
	if (sizeof(HeapEntry) != 16) return 1;
	if (sizeof(StableIndexedHeap) != 40) return 2;
	if (sizeof(StableHeapConfig) != 20) return 3;
	zero_bytes(&h, sizeof(h));
	zero_bytes(&c, sizeof(c));
	zero_bytes(&e, sizeof(e));
	if ((unsigned)((unsigned char *)&e.id - (unsigned char *)&e) != 8) return 4;
	if ((unsigned)((unsigned char *)&e._pad - (unsigned char *)&e) != 12) return 5;
	if ((unsigned)((unsigned char *)&h.pos_map - (unsigned char *)&h) != 4) return 6;
	if ((unsigned)((unsigned char *)&h.cap - (unsigned char *)&h) != 8) return 7;
	if ((unsigned)((unsigned char *)&h.len - (unsigned char *)&h) != 12) return 8;
	if ((unsigned)((unsigned char *)&h.pos_cap - (unsigned char *)&h) != 16) return 9;
	if ((unsigned)((unsigned char *)&h.order - (unsigned char *)&h) != 24) return 10;
	if ((unsigned)((unsigned char *)&h.next_seq - (unsigned char *)&h) != 32) return 11;
	if ((unsigned)((unsigned char *)&c.order - (unsigned char *)&c) != 8) return 12;
	if ((unsigned)((unsigned char *)&c.cap - (unsigned char *)&c) != 12) return 13;
	if (api.stable_len((const StableIndexedHeap *)0) != 0) return 14;
	return 0;
}

static int test_fifo_and_updates(void) {
	State s;
	Model m;
	u64 k;
	u32 id;
	unsigned i;
	const u32 expect_root[] = { 4, 5, 5, 5, 5 };
	const u32 expect_id[] = { 4, 1, 2, 3, 5 };

	if (!state_init(&s, CAP, 1)) return 1;
	m_clear(&m);
	for (i = 0; i < 5; i++) {
		u64 key = (i == 3) ? 4 : 5;
		u32 ident = (u32)i + 1;
		int ok = api.stable_push(&s.heap, key, ident);
		int mok = m_push(&m, key, ident);
		if (ok != mok) return 2;
		if (check_state(&s, &m)) return 3;
	}
	for (i = 0; i < 5; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 4;
		if (k != expect_root[i] || id != expect_id[i]) return 5;
		if (check_state(&s, &m)) return 6;
	}
	k = 0x1111111111111111ULL;
	id = 0x22222222U;
	if (api.stable_pop(&s.heap, &k, &id) != 0) return 7;
	if (k != 0x1111111111111111ULL || id != 0x22222222U) return 8;

	/* Updates preserve insertion order; equal decrease/increase allowed. */
	if (!state_init(&s, CAP, 1)) return 9;
	m_clear(&m);
	for (i = 0; i < 3; i++) {
		int ok = api.stable_push(&s.heap, 5, (u32)i + 1);
		int mok = m_push(&m, 5, (u32)i + 1);
		if (ok != mok) return 10;
		if (check_state(&s, &m)) return 11;
	}
	if (api.stable_decrease_key(&s.heap, 3, 5) != m_decrease(&m, 3, 5))
		return 12;
	if (api.stable_decrease_key(&s.heap, 2, 4) != m_decrease(&m, 2, 4))
		return 13;
	if (check_state(&s, &m)) return 14;
	if (api.stable_peek(&s.heap, &k, &id) != m_peek(&m, &k, &id)) return 15;
	if (k != 4 || id != 2) return 16;
	if (api.stable_pop(&s.heap, &k, &id) != m_pop(&m, &k, &id)) return 17;
	if (k != 4 || id != 2) return 18;
	if (api.stable_increase_key(&s.heap, 2, 5) != m_increase(&m, 2, 5))
		return 19;
	if (api.stable_decrease_key(&s.heap, 3, 6) != m_decrease(&m, 3, 6))
		return 20;
	if (api.stable_increase_key(&s.heap, 1, 4) != m_increase(&m, 1, 4))
		return 21;
	if (check_state(&s, &m)) return 22;
	for (i = 0; i < 3; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 23;
		if (check_state(&s, &m)) return 24;
	}

	/* Remove/reinsert gets a fresh sequence; failed remove leaves out_key. */
	if (!state_init(&s, CAP, 1)) return 25;
	m_clear(&m);
	for (i = 0; i < 3; i++) {
		int ok = api.stable_push(&s.heap, 5, (u32)i + 1);
		int mok = m_push(&m, 5, (u32)i + 1);
		if (ok != mok) return 26;
		if (check_state(&s, &m)) return 27;
	}
	k = 0xAAAAAAAAAAAAAAAAULL;
	if (api.stable_remove(&s.heap, 1, &k) != m_remove(&m, 1, &k))
		return 28;
	if (k != 5) return 29;
	k = 0xAAAAAAAAAAAAAAAAULL;
	if (api.stable_remove(&s.heap, 1, &k) != m_remove(&m, 1, &k))
		return 30;
	if (k != 0xAAAAAAAAAAAAAAAAULL) return 31;
	if (api.stable_push(&s.heap, 5, 1) != m_push(&m, 5, 1)) return 32;
	if (check_state(&s, &m)) return 33;
	for (i = 0; i < 3; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 34;
		if (i == 0 && id != 2) return 35;
		if (i == 1 && id != 3) return 36;
		if (i == 2 && id != 1) return 37;
	}
	return 0;
}

static int test_explicit_ties_and_exhaustion(void) {
	State s;
	Model m;
	u64 k;
	u32 id;
	u32 i;
	const u32 tie_ids[] = { 1, 2, 3, 4 };
	const u64 tie_vals[] = { 10, 5, 5, 7 };
	const u32 tie_order[] = { 2, 3, 4, 1 };

	if (!state_init(&s, CAP, 1)) return 1;
	m_clear(&m);
	for (i = 0; i < 4; i++) {
		int ok = api.stable_push_tie(&s.heap, 5, tie_ids[i], tie_vals[i]);
		int mok = m_push_tie(&m, 5, tie_ids[i], tie_vals[i]);
		if (ok != mok) return 2;
		if (check_state(&s, &m)) return 3;
	}
	for (i = 0; i < 4; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 4;
		if (id != tie_order[i]) return 5;
		if (check_state(&s, &m)) return 6;
	}
	if (api.stable_push(&s.heap, 5, 5) != m_push(&m, 5, 5)) return 7;
	if (s.order[0] != 0) return 8;
	if (api.stable_pop(&s.heap, &k, &id) != m_pop(&m, &k, &id)) return 9;
	if (id != 5) return 10;

	/* 64-bit and U64_MAX explicit tie ordering. */
	if (!state_init(&s, CAP, 1)) return 11;
	m_clear(&m);
	if (api.stable_push_tie(&s.heap, 0x8000000000000000ULL, 1,
							0xFFFFFFFFFFFFFFFFULL) !=
		m_push_tie(&m, 0x8000000000000000ULL, 1, 0xFFFFFFFFFFFFFFFFULL))
		return 12;
	if (api.stable_push_tie(&s.heap, 0x7FFFFFFFFFFFFFFFULL, 2,
							0xFFFFFFFFFFFFFFFFULL) !=
		m_push_tie(&m, 0x7FFFFFFFFFFFFFFFULL, 2, 0xFFFFFFFFFFFFFFFFULL))
		return 13;
	if (api.stable_push_tie(&s.heap, 0x7FFFFFFFFFFFFFFFULL, 3,
							0xFFFFFFFFFFFFFFFEULL) !=
		m_push_tie(&m, 0x7FFFFFFFFFFFFFFFULL, 3, 0xFFFFFFFFFFFFFFFEULL))
		return 14;
	if (api.stable_push_tie(&s.heap, 0x7FFFFFFFFFFFFFFFULL, 4,
							0xFFFFFFFFFFFFFFFFULL) !=
		m_push_tie(&m, 0x7FFFFFFFFFFFFFFFULL, 4, 0xFFFFFFFFFFFFFFFFULL))
		return 15;
	for (i = 0; i < 4; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 16;
		if (i == 0 && id != 3) return 17;
		if (i == 1 && id != 2) return 18;
		if (i == 2 && id != 4) return 19;
		if (i == 3 && id != 1) return 20;
	}

	/* Sequence exhaustion and no-silent-overflow increment. */
	if (!state_init(&s, CAP, 1)) return 21;
	m_clear(&m);
	if (api.stable_push(&s.heap, 7, 1) != m_push(&m, 7, 1)) return 22;
	s.heap.next_seq = U64_MAX - 1ULL;
	m.next_seq = U64_MAX - 1ULL;
	if (api.stable_push(&s.heap, 3, 2) != m_push(&m, 3, 2)) return 23;
	if (s.heap.next_seq != U64_MAX) return 24;
	if (check_state(&s, &m)) return 25;
	if (api.stable_push(&s.heap, 1, 3) != m_push(&m, 1, 3)) return 26;
	if (api.stable_push(&s.heap, 1, 3) != m_push(&m, 1, 3)) return 27;
	if (check_state(&s, &m)) return 28;
	k = 0x5555555555555555ULL;
	id = 0x55555555U;
	if (api.stable_peek(&s.heap, &k, &id) != m_peek(&m, &k, &id)) return 29;
	if (k != 3 || id != 2) return 30;
	if (api.stable_push_tie(&s.heap, 2, 3, 99) !=
		m_push_tie(&m, 2, 3, 99))
		return 31;
	if (check_state(&s, &m)) return 32;
	for (i = 0; i < 3; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 33;
		if (check_state(&s, &m)) return 34;
	}
	return 0;
}

static int test_capacity_null_and_invalid_init(void) {
	State s;
	Model m;
	u64 k;
	u32 id;
	u32 i;
	StableIndexedHeap raw;
	unsigned char *raw_bytes = (unsigned char *)&raw;
	StableHeapConfig cfg;
	HeapEntry entries[CAP];
	u32 pmap[CAP];
	u64 order[CAP];
	u32 snapshot[CAP];
	unsigned j;

	if (!state_init(&s, CAP, 1)) return 1;
	m_clear(&m);
	for (i = 0; i < CAP; i++) {
		u64 key = (i % 3 == 0) ? 3 : i;
		int ok = api.stable_push(&s.heap, key, i);
		int mok = m_push(&m, key, i);
		if (ok != mok) return 2;
	}
	for (i = 0; i < CAP; i++) snapshot[i] = s.entries[i].id;
	if (api.stable_push(&s.heap, 99, CAP) != 0) return 3;
	if (api.stable_push_tie(&s.heap, 99, 0, 1) != 0) return 4;
	if (api.stable_push(&s.heap, 2, 0) != 0) return 5;
	for (i = 0; i < CAP; i++)
		if (s.entries[i].id != snapshot[i]) return 6;
	if (check_state(&s, &m)) return 7;

	/* Null out-pointer shapes for peek and pop. */
	if (api.stable_peek(&s.heap, (u64 *)0, (u32 *)0) != 1) return 8;
	k = 0x1212121212121212ULL;
	if (api.stable_peek(&s.heap, &k, (u32 *)0) != 1) return 9;
	if (k != m.e[m_min(&m)].key) return 10;
	if (api.stable_pop(&s.heap, (u64 *)0, &id) != m_pop(&m, (u64 *)0, &id))
		return 11;
	if (api.stable_pop(&s.heap, &k, (u32 *)0) != m_pop(&m, &k, (u32 *)0))
		return 12;
	if (check_state(&s, &m)) return 13;
	if (api.stable_pop(&s.heap, (u64 *)0, (u32 *)0) !=
		m_pop(&m, (u64 *)0, (u32 *)0))
		return 14;

	/* Invalid init leaves h untouched. */
	for (j = 0; j < sizeof(raw); j++) raw_bytes[j] = (unsigned char)(0xA0 + j);
	for (i = 0; i < CAP; i++) {
		pmap[i] = 0x55555555U;
		order[i] = 0x6666666666666666ULL;
	}
	zero_bytes(entries, sizeof(entries));
	cfg.entries = &entries[0];
	cfg.pos_map = &pmap[0];
	cfg.order = &order[0];
	cfg.cap = CAP;
	cfg._pad = 0;
	if (api.stable_init((StableIndexedHeap *)0, &cfg) != 0) return 15;
	if (api.stable_init(&raw, (const StableHeapConfig *)0) != 0) return 16;
	cfg.entries = (HeapEntry *)0;
	if (api.stable_init(&raw, &cfg) != 0) return 17;
	cfg.entries = &entries[0];
	cfg.order = (u64 *)0;
	if (api.stable_init(&raw, &cfg) != 0) return 18;
	cfg.order = &order[0];
	cfg.cap = 0;
	if (api.stable_init(&raw, &cfg) != 0) return 19;
	cfg.cap = 0xFFFFFFFFU;
	if (api.stable_init(&raw, &cfg) != 0) return 20;
	for (j = 0; j < sizeof(raw); j++)
		if (raw_bytes[j] != (unsigned char)(0xA0 + j)) return 21;

	/* Regression vectors: reject overflowing byte-count multiplications and
	 * wrapping end-of-span pointer additions for entries, ties, and the
	 * optional map before mutating h or filling pos_map. */
	for (j = 0; j < sizeof(raw); j++) raw_bytes[j] = (unsigned char)(0xA0 + j);
	for (i = 0; i < CAP; i++) pmap[i] = 0x55555555U;
	cfg.entries = &entries[0];
	cfg.pos_map = (u32 *)0;
	cfg.order = &order[0];
	cfg.cap = 0xFFFFFFFEU; /* 16 * cap overflows 32-bit ILP32 bytes */
	if (api.stable_init(&raw, &cfg) != 0) return 22;
	cfg.cap = 0x10000000U; /* 16 * cap == 2^32 */
	if (api.stable_init(&raw, &cfg) != 0) return 23;
	cfg.cap = 0x0FFFFFFFU; /* entries bytes fit, but base + bytes wraps */
	if (api.stable_init(&raw, &cfg) != 0) return 24;
	cfg.entries = (HeapEntry *)0xFFFFFFF0U; /* explicit entries end-of-span +16 */
	cfg.cap = 1;
	if (api.stable_init(&raw, &cfg) != 0) return 25;
	cfg.entries = &entries[0];
	cfg.order = (u64 *)0xFFFFFFF8U; /* ties end-of-span +8 wraps */
	if (api.stable_init(&raw, &cfg) != 0) return 26;
	cfg.order = &order[0];
	cfg.pos_map = (u32 *)0xFFFFFFFCU; /* optional map end-of-span +4 wraps */
	if (api.stable_init(&raw, &cfg) != 0) return 27;
	cfg.pos_map = (u32 *)0;
	for (j = 0; j < sizeof(raw); j++)
		if (raw_bytes[j] != (unsigned char)(0xA0 + j)) return 28;
	for (i = 0; i < CAP; i++)
		if (pmap[i] != 0x55555555U) return 29;

	/* No fixed arbitrary cap ceiling: a representable large span is accepted
	 * based on the actual base pointers (init only writes h when map is null). */
	cfg.entries = (HeapEntry *)0x00000001U;
	cfg.order = (u64 *)0x00000010U;
	cfg.pos_map = (u32 *)0;
	cfg.cap = 0x0FFFFFFFU;
	if (api.stable_init(&raw, &cfg) != 1) return 30;
	if (raw.cap != 0x0FFFFFFFU || raw.len != 0 ||
		raw.pos_map != (u32 *)0 || raw.pos_cap != 0 || raw.next_seq != 0)
		return 31;
	return 0;
}

static int test_heapify_clear_and_stale(void) {
	State s;
	Model m;
	u64 k;
	u32 id;
	u32 i;
	struct Row {
		u64 key;
		u32 id;
		u64 order;
	} rows[8];
	HeapEntry saved_entries[CAP];
	u64 saved_order[CAP];
	u32 saved_pmap[CAP];
	u32 saved_len;
	u64 saved_next;

	rows[0].key = 50; rows[0].id = 1; rows[0].order = 30;
	rows[1].key = 20; rows[1].id = 2; rows[1].order = 10;
	rows[2].key = 50; rows[2].id = 3; rows[2].order = 5;
	rows[3].key = 10; rows[3].id = 4; rows[3].order = 40;
	rows[4].key = 20; rows[4].id = 5; rows[4].order = 20;
	rows[5].key = 50; rows[5].id = 6; rows[5].order = 1;
	rows[6].key = 20; rows[6].id = 7; rows[6].order = 10;
	rows[7].key = 10; rows[7].id = 8; rows[7].order = 50;

	if (!state_init(&s, CAP, 1)) return 1;
	m_clear(&m);
	for (i = 0; i < 8; i++) {
		s.entries[i].key = rows[i].key;
		s.entries[i].id = rows[i].id;
		s.entries[i]._pad = 0xEEEEEEEEU;
		s.order[i] = rows[i].order;
		m.e[rows[i].id].live = 1;
		m.e[rows[i].id].key = rows[i].key;
		m.e[rows[i].id].order = rows[i].order;
		m.count++;
	}
	m.next_seq = 51;
	s.heap.len = 8;
	s.heap.next_seq = 7;
	if (api.stable_heapify(&s.heap) != 1) return 2;
	if (check_state(&s, &m)) return 3;
	if (api.stable_push(&s.heap, 10, 9) != m_push(&m, 10, 9)) return 4;
	if (check_state(&s, &m)) return 5;
	k = 0;
	if (api.stable_remove(&s.heap, 5, &k) != m_remove(&m, 5, &k))
		return 6;
	if (k != 20) return 7;
	if (check_state(&s, &m)) return 8;
	while (s.heap.len != 0) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 9;
		if (check_state(&s, &m)) return 10;
	}

	/* Heapify duplicate rejection preserves entries/order/len/next_seq/pmap.
	 * Documented scratch exception: HeapEntry._pad may be modified while
	 * rejected heapify stages candidate positions, so _pad is deliberately
	 * excluded from the preservation comparison (only key/id are checked). */
	if (!state_init(&s, CAP, 1)) return 11;
	m_clear(&m);
	s.entries[0].key = 5; s.entries[0].id = 1; s.entries[0]._pad = 0xEEEEEEEEU;
	s.entries[1].key = 7; s.entries[1].id = 2; s.entries[1]._pad = 0xEEEEEEEEU;
	s.entries[2].key = 3; s.entries[2].id = 1; s.entries[2]._pad = 0xEEEEEEEEU;
	s.order[0] = 10; s.order[1] = 20; s.order[2] = 30;
	s.heap.len = 3;
	s.heap.next_seq = 77;
	for (i = 0; i < CAP; i++) s.pos_map[i] = 0x10000000U + i;
	for (i = 0; i < CAP; i++) {
		saved_entries[i] = s.entries[i];
		saved_order[i] = s.order[i];
		saved_pmap[i] = s.pos_map[i];
	}
	saved_len = s.heap.len;
	saved_next = s.heap.next_seq;
	if (api.stable_heapify(&s.heap) != 0) return 12;
	if (s.heap.len != saved_len || s.heap.next_seq != saved_next) return 13;
	for (i = 0; i < 3; i++) {
		if (s.entries[i].key != saved_entries[i].key ||
			s.entries[i].id != saved_entries[i].id)
			return 14;
		if (s.order[i] != saved_order[i]) return 15;
	}
	for (i = 0; i < CAP; i++)
		if (s.pos_map[i] != saved_pmap[i]) return 16;

	/* Other rejected heapify preconditions. */
	s.entries[2].id = CAP;
	if (api.stable_heapify(&s.heap) != 0) return 17;
	s.heap.len = CAP + 1;
	if (api.stable_heapify(&s.heap) != 0) return 18;
	if (api.stable_heapify((StableIndexedHeap *)0) != 0) return 19;
	if (!state_init(&s, CAP, 1)) return 20;
	s.heap.pos_cap = CAP - 1;
	if (api.stable_heapify(&s.heap) != 0) return 21;
	s.heap.pos_cap = CAP;
	s.heap.order = (u64 *)0;
	if (api.stable_heapify(&s.heap) != 0) return 22;
	s.heap.order = &s.order[0];
	s.heap.entries = (HeapEntry *)0;
	if (api.stable_heapify(&s.heap) != 0) return 23;

	/* Heapify max order saturates next_seq instead of wrapping. */
	if (!state_init(&s, CAP, 1)) return 24;
	s.entries[0].key = 1;
	s.entries[0].id = 1;
	s.order[0] = U64_MAX;
	s.heap.len = 1;
	if (api.stable_heapify(&s.heap) != 1) return 25;
	if (s.heap.next_seq != U64_MAX) return 26;
	if (api.stable_push(&s.heap, 0, 2) != 0) return 27;
	if (s.heap.len != 1) return 28;
	if (api.stable_push_tie(&s.heap, 0, 2, 0) != 1) return 29;
	if (s.heap.len != 2) return 30;

	/* Empty heapify leaves next_seq unchanged. */
	if (!state_init(&s, CAP, 1)) return 31;
	s.heap.next_seq = 42;
	if (api.stable_heapify(&s.heap) != 1) return 32;
	if (s.heap.next_seq != 42) return 33;

	/* Stale/corrupt pos_map rejected with no mutation. */
	if (!state_init(&s, CAP, 1)) return 34;
	m_clear(&m);
	if (api.stable_push(&s.heap, 5, 1) != m_push(&m, 5, 1)) return 35;
	if (api.stable_push(&s.heap, 6, 2) != m_push(&m, 6, 2)) return 36;
	if (api.stable_push(&s.heap, 4, 3) != m_push(&m, 4, 3)) return 37;
	{
		u32 saved_pos = s.pos_map[1];
		s.pos_map[1] = 1;
		if (api.stable_decrease_key(&s.heap, 1, 4) != 0) return 38;
		if (api.stable_increase_key(&s.heap, 1, 7) != 0) return 39;
		k = 0x9999999999999999ULL;
		if (api.stable_remove(&s.heap, 1, &k) != 0) return 40;
		if (k != 0x9999999999999999ULL) return 41;
		s.pos_map[1] = saved_pos;
	}
	if (check_state(&s, &m)) return 42;

	/* Clear resets len/next_seq and clears live pmap handles. */
	if (api.stable_push(&s.heap, 5, 4) != m_push(&m, 5, 4)) return 43;
	for (i = 0; i < s.heap.len; i++) {
		u32 live_id = s.entries[i].id;
		if (s.pos_map[live_id] != i) return 44;
	}
	api.stable_clear(&s.heap);
	m_clear(&m);
	if (check_state(&s, &m)) return 45;
	if (api.stable_push(&s.heap, 5, 1) != m_push(&m, 5, 1)) return 46;
	if (s.order[0] != 0) return 47;
	if (api.stable_push(&s.heap, 5, 2) != m_push(&m, 5, 2)) return 48;
	if (api.stable_pop(&s.heap, &k, &id) != m_pop(&m, &k, &id)) return 49;
	if (id != 1) return 50;
	api.stable_clear((StableIndexedHeap *)0);

	/* Heapify rebuilds a previously populated map transactionally. */
	if (!state_init(&s, CAP, 1)) return 51;
	m_clear(&m);
	if (api.stable_push(&s.heap, 5, 1) != m_push(&m, 5, 1)) return 52;
	if (api.stable_push(&s.heap, 6, 2) != m_push(&m, 6, 2)) return 53;
	if (api.stable_heapify(&s.heap) != 1) return 54;
	if (check_state(&s, &m)) return 55;
	s.entries[1].id = 1;
	saved_pmap[0] = s.pos_map[0];
	saved_pmap[1] = s.pos_map[1];
	if (api.stable_heapify(&s.heap) != 0) return 56;
	if (s.pos_map[0] != saved_pmap[0] || s.pos_map[1] != saved_pmap[1])
		return 57;
	return 0;
}

static int test_no_pos_map(void) {
	State s;
	Model m;
	u64 k;
	u32 id;
	u32 i;

	if (!state_init(&s, CAP, 0)) return 1;
	if (s.heap.pos_map != (u32 *)0 || s.heap.pos_cap != 0) return 2;
	m_clear(&m);
	if (api.stable_push(&s.heap, 5, 1) != m_push(&m, 5, 1)) return 3;
	if (api.stable_push(&s.heap, 5, 2) != m_push(&m, 5, 2)) return 4;
	if (api.stable_push_tie(&s.heap, 4, 3, 100) !=
		m_push_tie(&m, 4, 3, 100))
		return 5;
	if (api.stable_push(&s.heap, 5, 4) != m_push(&m, 5, 4)) return 6;
	if (check_state(&s, &m)) return 7;
	if (api.stable_decrease_key(&s.heap, 1, 1) != 0) return 8;
	if (api.stable_increase_key(&s.heap, 1, 9) != 0) return 9;
	k = 123;
	if (api.stable_remove(&s.heap, 1, &k) != 0) return 10;
	if (k != 123) return 11;
	if (api.stable_peek(&s.heap, &k, &id) != m_peek(&m, &k, &id))
		return 12;
	if (id != 3) return 13;
	if (api.stable_heapify(&s.heap) != 1) return 14;
	m.next_seq = 101; /* max explicit order was 100 */
	if (check_state(&s, &m)) return 15;
	for (i = 0; i < 4; i++) {
		int ok = api.stable_pop(&s.heap, &k, &id);
		int mok = m_pop(&m, &k, &id);
		if (ok != mok) return 16;
		if (check_state(&s, &m)) return 17;
	}
	if (api.stable_pop(&s.heap, &k, &id) != 0) return 18;
	/* No pos_map means no duplicate-id check from push; capacity still limits. */
	if (!state_init(&s, CAP, 0)) return 19;
	m_clear(&m);
	for (i = 0; i < CAP; i++)
		if (api.stable_push_tie(&s.heap, i, 1, i) != 1) return 20;
	if (api.stable_push_tie(&s.heap, 0, 2, 0) != 0) return 21;
	api.stable_clear(&s.heap);
	if (api.stable_len(&s.heap) != 0) return 22;
	return 0;
}

static u32 choose_live_id(Model *m, u32 roll) {
	u32 i, pick = roll % CAP;
	for (i = 0; i < CAP; i++) {
		u32 cand = (pick + i) % CAP;
		if (m->e[cand].live) return cand;
	}
	return pick;
}

static int random_phase(int explicit_ties, u32 steps, u64 seed, int base_code) {
	State s;
	Model m;
	u64 k;
	u32 id;
	u32 step;
	u32 i;
	int ok;
	int mok;
	u32 op;
	rng_state = seed;
	if (!state_init(&s, CAP, 1)) return base_code + 1;
	m_clear(&m);
	for (step = 0; step < steps; step++) {
		u32 r = rnd(100);
		if (m.count == 0) {
			op = 0;
		} else if (explicit_ties) {
			if (r < 30) op = 0;       /* push_tie */
			else if (r < 56) op = 1;  /* pop */
			else if (r < 68) op = 2;  /* remove */
			else if (r < 79) op = 3;  /* decrease */
			else if (r < 90) op = 4;  /* increase */
			else if (r < 96) op = 5;  /* peek */
			else op = 6;              /* clear */
		} else {
			if (r < 32) op = 0;       /* push */
			else if (r < 57) op = 1;  /* pop */
			else if (r < 69) op = 2;  /* remove */
			else if (r < 80) op = 3;  /* decrease */
			else if (r < 91) op = 4;  /* increase */
			else if (r < 96) op = 5;  /* peek */
			else op = 6;              /* clear */
		}

		if (op == 0) {
			id = rnd(CAP + 2);
			if (rnd(10) < 8) {
				u32 free_id = CAP;
				for (i = 0; i < CAP; i++) {
					u32 cand = (id + i) % CAP;
					if (!m.e[cand].live) { free_id = cand; break; }
				}
				if (free_id < CAP) id = free_id;
			}
			k = key_pool[rnd((u32)KEY_POOL_N)];
			if (explicit_ties) {
				u64 tie = key_pool[rnd((u32)KEY_POOL_N)];
				if (rnd(4) == 0) tie ^= ((u64)rnd(4) << 60);
				ok = api.stable_push_tie(&s.heap, k, id, tie);
				mok = m_push_tie(&m, k, id, tie);
			} else {
				ok = api.stable_push(&s.heap, k, id);
				mok = m_push(&m, k, id);
			}
			if (ok != mok) return base_code + 2;
		} else if (op == 1) {
			int mode = (int)rnd(4);
			u64 sentinel_k = 0xABCDEF0123456789ULL;
			u32 sentinel_i = 0xA5A5A5A5U;
			u64 ak = sentinel_k;
			u64 mk = sentinel_k;
			u32 ai = sentinel_i;
			u32 mi = sentinel_i;
			if (mode == 0) {
				mok = m_pop(&m, (u64 *)0, (u32 *)0);
				ok = api.stable_pop(&s.heap, (u64 *)0, (u32 *)0);
			} else if (mode == 1) {
				mok = m_pop(&m, &mk, (u32 *)0);
				ok = api.stable_pop(&s.heap, &ak, (u32 *)0);
				if (ok != mok) return base_code + 3;
				if (ok ? (ak != mk) : (ak != sentinel_k))
					return base_code + 4;
			} else if (mode == 2) {
				mok = m_pop(&m, (u64 *)0, &mi);
				ok = api.stable_pop(&s.heap, (u64 *)0, &ai);
				if (ok != mok) return base_code + 5;
				if (ok ? (ai != mi) : (ai != sentinel_i))
					return base_code + 6;
			} else {
				mok = m_pop(&m, &mk, &mi);
				ok = api.stable_pop(&s.heap, &ak, &ai);
				if (ok != mok) return base_code + 7;
				if (ok && (ak != mk || ai != mi)) return base_code + 8;
				if (!ok && (ak != sentinel_k || ai != sentinel_i))
					return base_code + 9;
			}
			if (ok != mok) return base_code + 10;
		} else if (op == 2) {
			id = rnd(CAP + 2);
			if (rnd(10) < 8) id = choose_live_id(&m, rnd(CAP));
			{
				int null_out = rnd(6) == 0;
				u64 sentinel = 0xDEADBEEFDEADBEEFULL;
				u64 ak = sentinel;
				u64 mk = sentinel;
				if (null_out) {
					ok = api.stable_remove(&s.heap, id, (u64 *)0);
					mok = m_remove(&m, id, (u64 *)0);
				} else {
					mok = m_remove(&m, id, &mk);
					ok = api.stable_remove(&s.heap, id, &ak);
					if (ok && ak != mk) return base_code + 7;
					if (!ok && ak != sentinel) return base_code + 8;
				}
				if (ok != mok) return base_code + 9;
			}
		} else if (op == 3) {
			id = rnd(CAP + 2);
			if (rnd(10) < 8) id = choose_live_id(&m, rnd(CAP));
			if (id < CAP && m.e[id].live && rnd(10) < 8) {
				u64 sub = rnd(3);
				k = (m.e[id].key < sub) ? 0 : m.e[id].key - sub;
			} else {
				k = key_pool[rnd((u32)KEY_POOL_N)];
			}
			mok = m_decrease(&m, id, k);
			ok = api.stable_decrease_key(&s.heap, id, k);
			if (ok != mok) return base_code + 10;
		} else if (op == 4) {
			id = rnd(CAP + 2);
			if (rnd(10) < 8) id = choose_live_id(&m, rnd(CAP));
			if (id < CAP && m.e[id].live && rnd(10) < 8) {
				u64 add = rnd(8);
				k = m.e[id].key + add;
				if (k < m.e[id].key) k = U64_MAX;
			} else {
				k = key_pool[rnd((u32)KEY_POOL_N)];
			}
			mok = m_increase(&m, id, k);
			ok = api.stable_increase_key(&s.heap, id, k);
			if (ok != mok) return base_code + 11;
		} else if (op == 5) {
			int mode = (int)rnd(4);
			if (mode == 0) {
				ok = api.stable_peek(&s.heap, (u64 *)0, (u32 *)0);
				mok = m_peek(&m, (u64 *)0, (u32 *)0);
			} else if (mode == 1) {
				u64 pk = 0x1111111111111111ULL;
				u64 mk = 0x1111111111111111ULL;
				mok = m_peek(&m, &mk, (u32 *)0);
				ok = api.stable_peek(&s.heap, &pk, (u32 *)0);
				if (ok != mok) return base_code + 12;
				if (ok ? (pk != mk) : (pk != 0x1111111111111111ULL))
					return base_code + 13;
			} else if (mode == 2) {
				u32 pi = 0x22222222U;
				u32 mi = 0x22222222U;
				mok = m_peek(&m, (u64 *)0, &mi);
				ok = api.stable_peek(&s.heap, (u64 *)0, &pi);
				if (ok != mok) return base_code + 14;
				if (ok ? (pi != mi) : (pi != 0x22222222U))
					return base_code + 15;
			} else {
				u64 pk = 0x1111111111111111ULL;
				u64 mk = 0x1111111111111111ULL;
				u32 pi = 0x22222222U;
				u32 mi = 0x22222222U;
				mok = m_peek(&m, &mk, &mi);
				ok = api.stable_peek(&s.heap, &pk, &pi);
				if (ok != mok) return base_code + 16;
				if (ok && (pk != mk || pi != mi)) return base_code + 17;
				if (!ok && (pk != mk || pi != mi)) return base_code + 18;
			}
			if (ok != mok) return base_code + 19;
		} else {
			api.stable_clear(&s.heap);
			m_clear(&m);
		}
		if (api.stable_len(&s.heap) != m.count) return base_code + 20;
		if (check_state(&s, &m)) return base_code + 21;
	}
	return 0;
}

static int run_all(const char *path) {
	int rc;
	if (!load_api(path)) return 1;
	rc = test_layout_and_loader();
	if (rc) return 10 + rc;
	rc = test_fifo_and_updates();
	if (rc) return 30 + rc;
	rc = test_explicit_ties_and_exhaustion();
	if (rc) return 70 + rc;
	rc = test_capacity_null_and_invalid_init();
	if (rc) return 110 + rc;
	rc = test_heapify_clear_and_stale();
	if (rc) return 150 + rc;
	rc = test_no_pos_map();
	if (rc) return 220 + rc;
	rc = random_phase(0, 400, 0x295A295A295A295AULL, 0);
	if (rc) return rc;
	rc = random_phase(1, 300, 0x295B295B295B295BULL, 80);
	if (rc) return rc;
	return 0;
}

#ifdef _WIN32
void start(void) {
	int rc = run_all("i386heap.dll");
	ExitProcess((unsigned)rc);
}
#else
int main(int argc, char **argv) {
	const char *path = argc > 1 ? argv[1] : "./libi386heap.so";
	return run_all(path);
}
#endif
