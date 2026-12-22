#include <stdint.h>

static unsigned char slots[8][128];
static unsigned int next_slot;

__attribute__((noinline, visibility("default")))
void *min_alloc(uintptr_t size)
{
	if (size == UINTPTR_MAX)
		return 0;
	return slots[next_slot++ & 7];
}

__attribute__((noinline, visibility("default")))
void *min_realloc(void *address, uintptr_t size)
{
	if (size == UINTPTR_MAX)
		return 0;
	return address;
}

__attribute__((noinline)) static void *small_caller(void) { return min_alloc(16); }
__attribute__((noinline)) static void *exact_caller(void) { return min_alloc(32); }
__attribute__((noinline)) static void *large_caller(void) { return min_alloc(64); }
__attribute__((noinline)) static void *shrink_caller(void *p) { return min_realloc(p, 16); }
__attribute__((noinline)) static void *fail_caller(void) { return min_alloc(UINTPTR_MAX); }

int main(void)
{
	void *s = small_caller();
	(void)s;
	void *e = exact_caller();
	void *l = large_caller();
	(void)l;
	shrink_caller(e);
	fail_caller();
	return 0;
}
