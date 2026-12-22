#include <stdint.h>

#ifndef COST_CALLS
#define COST_CALLS 10000
#endif

static unsigned char slots[8][64];
static unsigned int next_slot;

__attribute__((noinline, visibility("default")))
void *cost_alloc(uintptr_t size)
{
	if (size == UINTPTR_MAX)
		return 0;
	return slots[next_slot++ & 7];
}

__attribute__((noinline)) static void *cost_caller(uintptr_t size)
{
	return cost_alloc(size);
}

int main(void)
{
	for (int i = 0; i < COST_CALLS; ++i)
		cost_caller(32);
	return 0;
}
