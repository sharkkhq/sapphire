// tests/fixtures/i386/lock/linux_caller.c — Native i386 Linux C caller for std/i386/lock.asm
// Loads libsap_lock32.so with dlopen(RTLD_LOCAL), then exercises the cdecl API.
// Modes: N=negative/timed checks, W=wait timeout, H=hold forever, h=hold 150ms,
//        F=release clear-fail + unlock succeeds, Q=clock-fail bounded wait,
// T=try+holder(sig), d=holder free, A=acquire after stale, w=timed wait success,
// s=paused timed waiter (prints WAIT then TIMEOUT/ACQUIRED),
// C=50-iteration shared counter worker, V=verify counter == 200.

#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>

struct Lock {
	int32_t handle;
	int32_t meta_handle;
	uint32_t state;
	uint32_t flags;
	uint32_t pad;
};

struct LockHolder {
	uint32_t pid;
	uint32_t label_len;
	uint64_t acquired_ns;
	uint8_t label[64];
};

static int (*lock_open)(struct Lock *, const char *);
static int (*lock_try)(struct Lock *);
static int (*lock_try_labeled)(struct Lock *, const char *, size_t);
static int (*lock_acquire)(struct Lock *, uint64_t);
static int (*lock_acquire_labeled)(struct Lock *, uint64_t, const char *, size_t);
static int (*lock_release)(struct Lock *);
static int (*lock_close)(struct Lock *);
static int (*lock_holder)(struct Lock *, struct LockHolder *);

static uint64_t mono_ns(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int label_eq(const struct LockHolder *info, const char *label) {
	size_t n = strlen(label);
	return info->label_len == n && memcmp(info->label, label, n) == 0;
}

static int install_seccomp_block(unsigned int nr) {
	struct sock_filter filter[] = {
		BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (unsigned int)offsetof(struct seccomp_data, nr)),
		BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, nr, 0, 1),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ERRNO | (EACCES & SECCOMP_RET_DATA)),
		BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
	};
	struct sock_fprog prog = {
		.len = (unsigned short)(sizeof(filter) / sizeof(filter[0])),
		.filter = filter,
	};
	if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return 0;
	if (prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &prog) != 0) return 0;
	return 1;
}

static int load_api(void) {
	void *h = dlopen("./libsap_lock32.so", RTLD_NOW | RTLD_LOCAL);
	if (!h) {
		fprintf(stderr, "dlopen: %s\n", dlerror());
		return 0;
	}
	lock_open = dlsym(h, "open");
	lock_try = dlsym(h, "try");
	lock_try_labeled = dlsym(h, "try_labeled");
	lock_acquire = dlsym(h, "acquire");
	lock_acquire_labeled = dlsym(h, "acquire_labeled");
	lock_release = dlsym(h, "release");
	lock_close = dlsym(h, "close");
	lock_holder = dlsym(h, "holder");
	return lock_open && lock_try && lock_try_labeled && lock_acquire &&
	       lock_acquire_labeled && lock_release && lock_close && lock_holder;
}

static int mode_hold(const char *path, const char *label, uint64_t duration_ns) {
	struct Lock lk;
	memset(&lk, 0, sizeof(lk));
	int r = lock_open(&lk, path);
	if (r != 0) return 20;
	r = lock_acquire_labeled(&lk, 2000000000ULL, label, strlen(label));
	if (r != 0) return 21;
	puts("READY");
	fflush(stdout);
	if (duration_ns == 0) {
		for (;;) sleep(30);
	}
	struct timespec req = { (time_t)(duration_ns / 1000000000ULL),
	                        (long)(duration_ns % 1000000000ULL) };
	while (nanosleep(&req, &req) != 0 && errno == EINTR) {}
	if (lock_release(&lk) != 0) return 22;
	if (lock_close(&lk) != 0) return 23;
	return 0;
}

static int mode_contend(const char *path, const char *label) {
	struct Lock lk;
	struct LockHolder info;
	memset(&lk, 0, sizeof(lk));
	memset(&info, 0, sizeof(info));
	if (lock_open(&lk, path) != 0) return 2;
	if (lock_try(&lk) != 1) return 3;
	if (lock_holder(&lk, &info) != 1) return 4;
	if (!label_eq(&info, label) || info.pid == 0) return 5;
	printf("%u\n", info.pid);
	fflush(stdout);
	if (lock_close(&lk) != 0) return 6;
	return 0;
}

static int mode_diag_free(const char *path) {
	struct Lock lk;
	struct LockHolder info;
	memset(&lk, 0, sizeof(lk));
	memset(&info, 0, sizeof(info));
	if (lock_open(&lk, path) != 0) return 2;
	int r = lock_holder(&lk, &info);
	if (r != 0) return 3;
	if (lock_close(&lk) != 0) return 4;
	return 0;
}

static int mode_acquire_after(const char *path, const char *label) {
	struct Lock lk;
	struct LockHolder info;
	memset(&lk, 0, sizeof(lk));
	memset(&info, 0, sizeof(info));
	if (lock_open(&lk, path) != 0) return 2;
	if (lock_try_labeled(&lk, label, strlen(label)) != 0) return 3;
	if (lock_holder(&lk, &info) != 1) return 4;
	if (!label_eq(&info, label) || info.pid != (uint32_t)getpid()) return 5;
	if (lock_release(&lk) != 0) return 6;
	if (lock_close(&lk) != 0) return 7;
	return 0;
}

static int mode_wait_timeout(const char *path) {
	struct Lock l1, l2;
	memset(&l1, 0, sizeof(l1));
	memset(&l2, 0, sizeof(l2));
	if (lock_open(&l1, path) != 0) return 2;
	if (lock_try(&l1) != 0) return 3;
	if (lock_open(&l2, path) != 0) return 4;
	uint64_t t0 = mono_ns();
	int r = lock_acquire(&l2, 5000000ULL);
	uint64_t t1 = mono_ns();
	if (r != 1) return 5;
	if (t1 - t0 < 1000000ULL) return 6;
	if (lock_release(&l1) != 0) return 7;
	if (lock_close(&l1) != 0) return 8;
	if (lock_close(&l2) != 0) return 9;
	return 0;
}

static int mode_wait_success(const char *path, const char *label) {
	struct Lock lk;
	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, path) != 0) return 2;
	uint64_t t0 = mono_ns();
	if (lock_acquire_labeled(&lk, 2000000000ULL, label, strlen(label)) != 0) return 3;
	uint64_t elapsed = mono_ns() - t0;
	if (elapsed < 50000000ULL) return 4;
	if (lock_release(&lk) != 0) return 5;
	if (lock_close(&lk) != 0) return 6;
	puts("ACQUIRED");
	return 0;
}

static int mode_late_wait(const char *path, const char *label) {
	struct Lock lk;
	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, path) != 0) return 2;
	puts("WAIT");
	fflush(stdout);
	int r = lock_acquire_labeled(&lk, 400000000ULL, label, strlen(label));
	if (r == 1) {
		puts("TIMEOUT");
		fflush(stdout);
		if (lock_close(&lk) != 0) return 4;
		return 0;
	}
	if (r == 0) {
		puts("ACQUIRED");
		fflush(stdout);
		lock_release(&lk);
		lock_close(&lk);
		return 3;
	}
	return 5;
}

// Release metadata clear failure with successful unlocks: stale bytes remain but
// markers are released, so holder reports free and a new holder replaces payload.
static int mode_release_clear_fail(const char *path, const char *label) {
	struct Lock lk;
	struct LockHolder info;
	memset(&lk, 0, sizeof(lk));
	memset(&info, 0, sizeof(info));
	if (lock_open(&lk, path) != 0) return 2;
	if (lock_try_labeled(&lk, label, strlen(label)) != 0) return 3;
	if (lock_holder(&lk, &info) != 1 || !label_eq(&info, label)) return 4;
	if (!install_seccomp_block(181)) return 5; // pwrite64 -> EACCES
	int r = lock_release(&lk);
	if (r >= 0) return 6;
	if (lk.state != 1) return 7;
	memset(&info, 0, sizeof(info));
	if (lock_holder(&lk, &info) != 0) return 8;
	int fd = open(path, O_RDONLY);
	if (fd < 0) return 9;
	char stale[64];
	size_t len = strlen(label);
	if (len > sizeof(stale)) return 10;
	if (pread(fd, stale, len, 64 + 32) != (ssize_t)len) {
		close(fd);
		return 11;
	}
	close(fd);
	if (memcmp(stale, label, len) != 0) return 12;
	if (lock_close(&lk) != 0) return 13;
	return 0;
}

// Clock syscall failure during a bounded acquire must propagate ERR_IO (-5), not hang.
static int mode_clock_fail(const char *path) {
	struct Lock l1, l2;
	memset(&l1, 0, sizeof(l1));
	memset(&l2, 0, sizeof(l2));
	if (lock_open(&l1, path) != 0) return 2;
	if (lock_open(&l2, path) != 0) return 3;
	if (lock_try(&l1) != 0) return 4;
	if (!install_seccomp_block(403)) return 5; // clock_gettime64 -> EACCES
	int r = lock_acquire(&l2, 10000000ULL);
	if (r != -5) return 6;
	if (lock_release(&l1) != 0) return 7;
	if (lock_close(&l1) != 0) return 8;
	if (lock_close(&l2) != 0) return 9;
	return 0;
}

static int mode_negative(const char *path) {
	struct Lock lk;
	struct LockHolder info;
	const char badpath[] = "/tmp/opencode/no_such_lock_dir_310/lock";
	memset(&lk, 0, sizeof(lk));
	memset(&info, 0, sizeof(info));

	if (lock_open(NULL, path) != -22) return 2;
	if (lock_open(&lk, NULL) != -22) return 3;
	if (lock_open(&lk, path) != 0) return 4;
	if (lock_open(&lk, path) != -16) return 5;
	if (fcntl(lk.handle, F_GETFD) < 0 ||
	    (fcntl(lk.handle, F_GETFD) & FD_CLOEXEC) == 0) return 6;
	char long_label[64];
	memset(long_label, 'x', sizeof(long_label));
	if (lock_try_labeled(&lk, long_label, 64) != -34) return 7;
	if (lock_try_labeled(&lk, NULL, 1) != -22) return 8;
	if (lock_try(NULL) != -22) return 9;
	if (lock_try_labeled(&lk, NULL, 0) != 0) return 10;
	if (lock_try(&lk) != -16) return 11;
	if (lock_holder(&lk, &info) != 1) return 12;
	if (info.pid != (uint32_t)getpid() || info.label_len != 0) return 13;
	if (lock_release(&lk) != 0) return 14;
	if (lock_release(&lk) != -16) return 15;
	memset(&info, 0, sizeof(info));
	if (lock_holder(&lk, &info) != 0) return 16;
	if (lock_holder(NULL, &info) != -22) return 17;
	if (lock_holder(&lk, NULL) != -22) return 18;
	if (lock_close(&lk) != 0) return 19;
	if (lock_close(&lk) != 0) return 20;
	if (lock_try(&lk) != -16) return 21;

	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, badpath) >= 0) return 22;
	// Close failure propagates, invalidates state, double close succeeds.
	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, path) != 0) return 23;
	lk.handle = 1234567;
	if (lock_close(&lk) >= 0) return 24;
	if (lk.state != 0) return 25;
	if (lock_close(&lk) != 0) return 26;
	// Release failure marks STATE_INVALID and blocks reuse until close.
	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, path) != 0) return 27;
	if (lock_try(&lk) != 0) return 28;
	lk.handle = 1234567;
	if (lock_release(&lk) >= 0) return 29;
	if (lk.state != 3) return 30;
	if (lock_try(&lk) != -16) return 31;
	if (lock_close(&lk) >= 0) return 32;
	if (lk.state != 0) return 33;
	if (lock_close(&lk) != 0) return 34;
	// Close on a held handle with a failing release still closes/invalidates.
	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, path) != 0) return 35;
	if (lock_try(&lk) != 0) return 36;
	lk.handle = 1234567;
	if (lock_close(&lk) >= 0) return 37;
	if (lk.state != 0) return 38;
	// Holder propagates probe failures for an invalid handle instead of BUSY/free.
	memset(&lk, 0, sizeof(lk));
	memset(&info, 0, sizeof(info));
	if (lock_open(&lk, path) != 0) return 39;
	int saved = lk.handle;
	lk.handle = 1234567;
	if (lock_holder(&lk, &info) >= 0) return 40;
	lk.handle = saved;
	if (lock_close(&lk) != 0) return 41;
	return 0;
}

static int mode_worker(const char *lock_path, const char *label, const char *data_path) {
	struct Lock lk;
	memset(&lk, 0, sizeof(lk));
	if (lock_open(&lk, lock_path) != 0) return 2;
	int fd = open(data_path, O_RDWR);
	if (fd < 0) return 3;
	for (int i = 0; i < 50; i++) {
		if (lock_acquire_labeled(&lk, 2000000000ULL, label, strlen(label)) != 0) {
			close(fd);
			return 4;
		}
		uint64_t value = 0;
		if (pread(fd, &value, sizeof(value), 0) != (ssize_t)sizeof(value)) {
			close(fd);
			return 5;
		}
		value++;
		if (pwrite(fd, &value, sizeof(value), 0) != (ssize_t)sizeof(value)) {
			close(fd);
			return 6;
		}
		if (lock_release(&lk) != 0) {
			close(fd);
			return 7;
		}
	}
	close(fd);
	if (lock_close(&lk) != 0) return 8;
	return 0;
}

static int mode_verify(const char *data_path) {
	int fd = open(data_path, O_RDWR);
	if (fd < 0) return 2;
	uint64_t value = 0;
	if (pread(fd, &value, sizeof(value), 0) != (ssize_t)sizeof(value)) {
		close(fd);
		return 3;
	}
	close(fd);
	return value == 200 ? 0 : 4;
}

int main(int argc, char **argv) {
	if (argc < 2) return 99;
	if (!load_api()) return 98;
	const char *mode = argv[1];
	if (!strcmp(mode, "N") && argc >= 3) return mode_negative(argv[2]);
	if (!strcmp(mode, "W") && argc >= 3) return mode_wait_timeout(argv[2]);
	if (!strcmp(mode, "H") && argc >= 4) return mode_hold(argv[2], argv[3], 0);
	if (!strcmp(mode, "h") && argc >= 4) return mode_hold(argv[2], argv[3], 150000000ULL);
	if (!strcmp(mode, "T") && argc >= 4) return mode_contend(argv[2], argv[3]);
	if (!strcmp(mode, "d") && argc >= 3) return mode_diag_free(argv[2]);
	if (!strcmp(mode, "A") && argc >= 4) return mode_acquire_after(argv[2], argv[3]);
	if (!strcmp(mode, "F") && argc >= 4) return mode_release_clear_fail(argv[2], argv[3]);
	if (!strcmp(mode, "Q") && argc >= 3) return mode_clock_fail(argv[2]);
	if (!strcmp(mode, "w") && argc >= 4) return mode_wait_success(argv[2], argv[3]);
	if (!strcmp(mode, "s") && argc >= 4) return mode_late_wait(argv[2], argv[3]);
	if (!strcmp(mode, "C") && argc >= 5) return mode_worker(argv[2], argv[3], argv[4]);
	if (!strcmp(mode, "V") && argc >= 3) return mode_verify(argv[2]);
	return 97;
}
