#include <stdint.h>

static unsigned char alloc_slots[8][64];
static unsigned char move_slots[8][64];
static unsigned char calloc_slots[8][64];
static unsigned int next_alloc;
static unsigned int next_move;
static unsigned int next_calloc;
static volatile int fail_realloc;
static volatile int fail_calloc;

__attribute__((noinline, visibility("default")))
void *op_alloc(uintptr_t size)
{
	if (size == UINTPTR_MAX)
		return 0;
	return alloc_slots[next_alloc++ & 7];
}

__attribute__((noinline, visibility("default")))
void op_free(void *address)
{
	(void)address;
}

__attribute__((noinline, visibility("default")))
void *op_realloc(void *address, uintptr_t size)
{
	if (fail_realloc || size == UINTPTR_MAX)
		return 0;
	if (size == 80)
		return address;
	return move_slots[next_move++ & 7];
}

__attribute__((noinline, visibility("default")))
void *op_calloc(uintptr_t count, uintptr_t size)
{
	if (fail_calloc || (size != 0 && count > UINTPTR_MAX / size))
		return 0;
	return calloc_slots[next_calloc++ & 7];
}

__attribute__((noinline, visibility("default")))
void *op_calloc_wide(uintptr_t count, uintptr_t size)
{
	(void)count;
	(void)size;
	return calloc_slots[next_calloc++ & 7];
}

__attribute__((noinline)) static void *caller_a(void) { return op_alloc(16); }
__attribute__((noinline)) static void *caller_b(void) { return op_alloc(48); }
__attribute__((noinline)) static void *caller_c(void) { return op_alloc(96); }
__attribute__((noinline)) static void *caller_d(void) { return op_alloc(16); }
__attribute__((noinline)) static void *realloc_caller(void *p, uintptr_t n) { return op_realloc(p, n); }
__attribute__((noinline)) static void *calloc_caller(uintptr_t c, uintptr_t s) { return op_calloc(c, s); }
__attribute__((noinline)) static void *wide_caller(uintptr_t c, uintptr_t s) { return op_calloc_wide(c, s); }

int main(void)
{
	void *a = caller_a();
	void *b = caller_b();
	void *c = caller_c();
	void *d = caller_d();
	(void)d;
	void *moved = realloc_caller(a, 64);
	realloc_caller(moved, 80);
	fail_realloc = 1;
	realloc_caller(b, 128);
	fail_realloc = 0;
	calloc_caller(4, 12);
	calloc_caller(UINTPTR_MAX, 2);
	wide_caller(UINTPTR_MAX, 2);
	(void)c;
	return 0;
}
