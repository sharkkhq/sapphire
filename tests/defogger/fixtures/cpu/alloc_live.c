#include <stdint.h>

static unsigned char slots[4][256];
static int next_slot;

__attribute__((noinline, visibility("default")))
void *fixture_alloc(uintptr_t size)
{
	if (size == UINTPTR_MAX)
		return 0;
	int slot = next_slot++ & 3;
	return slots[slot];
}

__attribute__((noinline, visibility("default")))
void fixture_free(void *address)
{
	(void)address;
}

__attribute__((noinline, visibility("default")))
void *fixture_reserve(uintptr_t size)
{
	return size == UINTPTR_MAX ? 0 : slots[0];
}

__attribute__((noinline, visibility("default")))
int fixture_commit(void *address, uintptr_t size)
{
	return address && size != UINTPTR_MAX ? 0 : -1;
}

__attribute__((noinline, visibility("default")))
void *fixture_map(uintptr_t size)
{
	(void)size;
	return (void *)(uintptr_t)-1;
}

__attribute__((noinline, visibility("default")))
void *fixture_arg8(uintptr_t a, uintptr_t b, uintptr_t c, uintptr_t d,
	uintptr_t e, uintptr_t f, uintptr_t g, uintptr_t h)
{
	(void)a; (void)b; (void)c; (void)d; (void)e; (void)f; (void)g;
	return h ? slots[0] : 0;
}

__attribute__((noinline, visibility("default")))
void *recursive_alloc(uintptr_t depth)
{
	if (depth != 0)
		return recursive_alloc(depth - 1);
	return slots[3];
}

__attribute__((noinline)) static void *caller_a(void)
{
	return fixture_alloc(32);
}

__attribute__((noinline)) static void *caller_b(void)
{
	return fixture_alloc(48);
}

int main(void)
{
	void *a = caller_a();
	void *b = caller_b();
	fixture_free(a);
	fixture_alloc(32);
	fixture_reserve(UINTPTR_MAX);
	fixture_commit(b, UINTPTR_MAX);
	fixture_map(UINTPTR_MAX);
	fixture_arg8(0, 0, 0, 0, 0, 0, 0, 32);
	recursive_alloc(2);
	return 0;
}
