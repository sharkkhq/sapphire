#include <stdint.h>
#include <string.h>

static unsigned char slots[8][64];
static unsigned int next_slot;
static void *reuse_ptr;
static int reuse_ready;

__attribute__((noinline, visibility("default")))
void *reg_alloc(uintptr_t size)
{
	if (size == UINTPTR_MAX)
		return 0;
	if (reuse_ready) {
		reuse_ready = 0;
		return reuse_ptr;
	}
	return slots[next_slot++ & 7];
}

__attribute__((noinline, visibility("default")))
void reg_free(void *address)
{
	(void)address;
}

__attribute__((noinline, visibility("default")))
void *reg_realloc(void *address, uintptr_t size)
{
	if (size == 0)
		return 0;
	if (size == 999) {
		reuse_ptr = address;
		reuse_ready = 1;
		reg_free(address);
		reg_alloc(16);
		return slots[7];
	}
	return address;
}

__attribute__((noinline, visibility("default")))
void *reg_calloc(uintptr_t count, uintptr_t size)
{
	(void)count;
	(void)size;
	return slots[next_slot++ & 7];
}

__attribute__((noinline)) static void *zero_caller(uintptr_t n) { return reg_alloc(n); }
__attribute__((noinline)) static void *zero_realloc_caller(void *p) { return reg_realloc(p, 0); }
__attribute__((noinline)) static void *reuse_caller(void *p) { return reg_realloc(p, 999); }
__attribute__((noinline)) static void *overflow_caller(uintptr_t c, uintptr_t s) { return reg_calloc(c, s); }
__attribute__((noinline)) static void *cycle_alloc_caller(uintptr_t n) { return reg_alloc(n); }
__attribute__((noinline)) static void cycle_free_caller(void *p) { reg_free(p); }

int main(int argc, char **argv)
{
	if (argc != 2)
		return 2;
	if (strcmp(argv[1], "zero") == 0) {
		void *a = zero_caller(32);
		zero_realloc_caller(a);
		void *b = zero_caller(128);
		zero_realloc_caller(b);
		return 0;
	}
	if (strcmp(argv[1], "reuse") == 0) {
		void *p = reg_alloc(32);
		reuse_caller(p);
		return 0;
	}
	if (strcmp(argv[1], "overflow") == 0) {
		overflow_caller(UINTPTR_MAX, UINTPTR_MAX);
		overflow_caller(UINTPTR_MAX, UINTPTR_MAX);
		return 0;
	}
	if (strcmp(argv[1], "cycles") == 0) {
		for (int i = 0; i < 200; ++i) {
			void *p = cycle_alloc_caller(32);
			cycle_free_caller(p);
			cycle_alloc_caller(UINTPTR_MAX);
		}
		return 0;
	}
	return 3;
}
