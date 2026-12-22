#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>

static unsigned char slots[4][64];
static unsigned int next_slot;

__attribute__((noinline, visibility("default")))
void *tracked_alloc(uintptr_t size)
{
	(void)size;
	return slots[next_slot++ & 3];
}

__attribute__((noinline, visibility("default")))
void tracked_free(void *address)
{
	(void)address;
}

typedef void *(*module_fn)(uintptr_t);

int main(int argc, char **argv)
{
	if (argc != 4)
		return 2;
	void *first = dlopen(argv[1], RTLD_NOW);
	if (!first)
		return 3;
	module_fn fn_a = (module_fn)(uintptr_t)dlsym(first, "module_call");
	if (!fn_a)
		return 4;
	void *pa = fn_a(32);
	tracked_free(pa);
	if (dlclose(first))
		return 5;
	void *second = dlopen(argv[2], RTLD_NOW);
	if (!second)
		return 6;
	module_fn fn_b = (module_fn)(uintptr_t)dlsym(second, "module_call");
	if (!fn_b)
		return 7;
	FILE *report = fopen(argv[3], "w");
	if (!report)
		return 8;
	fprintf(report, "%p %p\n", (void *)(uintptr_t)fn_a, (void *)(uintptr_t)fn_b);
	fclose(report);
	fn_b(48);
	return 0;
}
