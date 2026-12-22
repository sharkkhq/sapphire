#include <stdint.h>

extern void *tracked_alloc(uintptr_t);

__attribute__((noinline, visibility("default")))
void *module_call(uintptr_t size)
{
	return tracked_alloc(size);
}
