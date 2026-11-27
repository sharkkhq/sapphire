CC      ?= gcc
CFLAGS  := -std=c17 -Wall -Wextra -Werror -Wpedantic -O2 -g
LDFLAGS :=

LIB_SRCS := \
	src/common.c \
	src/lexer.c \
	src/expr.c \
	src/asm_core.c \
	src/shader.c \
	src/elf64_obj.c \
	src/scoped_ext.c \
	src/advise.c \
	src/x86_asm.c \
	src/x86_disasm.c \
	src/aarch64_asm.c \
	src/aarch64_disasm.c

LIB_OBJS := $(LIB_SRCS:.c=.o)

.PHONY: all clean test test-asan selfhost test-selfhost test-std test-obj test-simd bench-simd test-gfx test-gpu

all: kyogre

kyogre: $(LIB_OBJS) src/main.o
	$(CC) $(CFLAGS) -o $@ $^ $(LDFLAGS)

kyogre-selfhost: kyogre selfhost/*.asm std/abi/*.asm
	./kyogre as --arch aarch64 selfhost/kyogre.asm -o kyogre-selfhost.s1
	chmod +x kyogre-selfhost.s1
	./kyogre-selfhost.s1 as --arch aarch64 selfhost/kyogre.asm -o $@
	chmod +x $@
	cmp kyogre-selfhost.s1 $@
	rm -f kyogre-selfhost.s1

selfhost: kyogre-selfhost

tests/test_runner: $(LIB_OBJS) tests/test_runner.o
	$(CC) $(CFLAGS) -o $@ $^ $(LDFLAGS)

%.o: %.c src/common.h src/lexer.h src/expr.h src/asm_core.h src/shader.h src/elf64_obj.h src/scoped_ext.h src/advise.h src/x86.h src/aarch64.h
	$(CC) $(CFLAGS) -Isrc -c $< -o $@

test: kyogre tests/test_runner
	./tests/test_runner
	bash tests/verify_oracle.sh

test-selfhost: kyogre
	bash tests/test_selfhost.sh

test-std: kyogre kyogre-selfhost
	bash tests/test_std.sh

test-obj: kyogre
	bash tests/test_obj.sh

test-simd: kyogre
	bash tests/test_simd.sh
	bash tests/test_std_simd.sh
	bash tests/test_std_simd_x64.sh

bench-simd: kyogre
	bash tests/test_std_simd.sh --bench

test-gfx: kyogre kyogre-selfhost
	bash tests/test_gfx.sh

test-gpu: kyogre kyogre-selfhost
	bash tests/test_gpu.sh

test-asan:
	$(CC) -std=c17 -Wall -Wextra -Werror -Wpedantic -O1 -g -fsanitize=address,undefined \
		-Isrc $(LIB_SRCS) tests/test_runner.c -o /tmp/test_runner_asan
	/tmp/test_runner_asan
	rm -f /tmp/test_runner_asan

clean:
	rm -f kyogre kyogre-selfhost kyogre-selfhost.s1 kyogre_s1 kyogre_s2 kyogre_s3 $(LIB_OBJS) src/main.o tests/test_runner tests/test_runner.o
