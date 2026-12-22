#define _GNU_SOURCE
#include <stdint.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <unistd.h>

static unsigned char slots[1024];
static volatile unsigned int next_slot;

__attribute__((noinline, visibility("default")))
void *attach_alloc(uintptr_t size)
{
	(void)size;
	return &slots[next_slot++ % 1024];
}

__attribute__((noinline, visibility("default")))
void loop_point(void)
{
	__asm__ volatile("nop");
}

int main(int argc, char **argv)
{
	char command;
	if (argc != 2 || atoi(argv[1]) <= 0 || prctl(PR_SET_PTRACER, atoi(argv[1]), 0, 0, 0)) return 1;
	if (write(1, "R", 1) != 1) return 2;
	while (read(0, &command, 1) == 1 && command == 'a') {
		attach_alloc(16);
		loop_point();
		if (write(1, "K", 1) != 1) return 3;
	}
	return 0;
}
