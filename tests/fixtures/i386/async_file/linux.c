#define _GNU_SOURCE
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "api.h"

#define FAIL(n)                                                                \
  do {                                                                         \
    fprintf(stderr, "line %d: %d\n", __LINE__, (n));                           \
    return (n);                                                                \
  } while (0)
typedef int32_t (*one)(AsyncFileJob *);
typedef int32_t (*read_fn)(AsyncFileJob *, const char *, uint32_t);
typedef int32_t (*write_fn)(AsyncFileJob *, const char *, const void *,
                            uint32_t);
typedef int32_t (*copy_fn)(AsyncFileJob *, const char *, const char *);
typedef int32_t (*wait_fn)(AsyncFileJob *, uint64_t);

static int done(AsyncFileJob *j, wait_fn wait, int32_t expected) {
  if (wait(j, 500000000ULL) != 1)
    return 1;
  return j->result != expected;
}
static unsigned long long mono_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (unsigned long long)ts.tv_sec * 1000 + (unsigned)ts.tv_nsec / 1000000;
}
int main(int argc, char **argv) {
  if (argc != 3)
    return 90;
  void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!h) {
    fputs(dlerror(), stderr);
    return 91;
  }
  void (*init)(AsyncFileJob *) = dlsym(h, "init");
  read_fn rs = dlsym(h, "read_start");
  write_fn ws = dlsym(h, "write_start");
  copy_fn cs = dlsym(h, "copy_start");
  one af_poll = dlsym(h, "poll"), release = dlsym(h, "release");
  wait_fn wait = dlsym(h, "wait");
  if (!init || !rs || !ws || !cs || !af_poll || !release || !wait)
    return 92;
  char a[512], b[512], fifo[512];
  snprintf(a, sizeof(a), "%s/src", argv[2]);
  snprintf(b, sizeof(b), "%s/dst", argv[2]);
  snprintf(fifo, sizeof(fifo), "%s/fifo", argv[2]);
  mkdir(argv[2], 0700);
  unlink(a);
  unlink(b);
  unlink(fifo);
  AsyncFileJob j;
  init(&j);
  if (rs(0, a, 0) != -1000 || af_poll(0) != -1000 || wait(0, 0) != -1000)
    FAIL(1);
  const size_t n = 180000;
  unsigned char *payload = malloc(n);
  if (!payload)
    return 93;
  for (size_t i = 0; i < n; i++)
    payload[i] = (unsigned char)i;
  if (ws(&j, a, payload, n) != 0)
    FAIL(2);
  memset(payload, 0, n);
  if (done(&j, wait, (int32_t)n))
    FAIL(3);
  if (release(&j))
    FAIL(4);
  free(payload);
  init(&j);
  if (rs(&j, a, 0) != 0)
    FAIL(5);
  if (done(&j, wait, (int32_t)n))
    FAIL(6);
  if (j.length != n || ((unsigned char *)(uintptr_t)j.data)[179999] != 31)
    FAIL(7);
  if (release(&j))
    FAIL(8);
  init(&j);
  if (rs(&j, a, n) != 0)
    FAIL(9);
  if (done(&j, wait, (int32_t)n))
    FAIL(10);
  if (release(&j))
    FAIL(11);
  init(&j);
  if (rs(&j, a, n - 1) != 0)
    FAIL(12);
  if (wait(&j, 500000000ULL) != 1 || j.result != -1004)
    FAIL(13);
  if (release(&j))
    FAIL(14);
  init(&j);
  char old[64] = "old-destination";
  int fd = open(b, O_WRONLY | O_CREAT | O_TRUNC, 0600);
  if (fd < 0)
    return 94;
  write(fd, old, strlen(old));
  close(fd);
  if (cs(&j, a, b) != 0)
    FAIL(15);
  if (done(&j, wait, (int32_t)n))
    FAIL(16);
  if (release(&j))
    FAIL(17);
  init(&j);
  if (cs(&j, "missing-source", b) != 0)
    FAIL(24);
  if (wait(&j, 500000000ULL) != 1 || j.result >= 0 || j.result == -1006)
    FAIL(25);
  if (release(&j))
    FAIL(26);
  fd = open(b, O_RDONLY);
  char check[5];
  if (fd < 0 || read(fd, check, 5) != 5 || memcmp(check, "\0\1\2\3\4", 5))
    FAIL(18);
  close(fd);
  void (*fault)(int) = dlsym(h, "set_fault");
  void (*track)(uintptr_t) = dlsym(h, "track");
  int (*freed)(void) = dlsym(h, "was_freed");
  if (fault) {
    if (!track || !freed) FAIL(29);
    for (int mode = 1; mode <= 3; ++mode) {
      if (mode != 3) {
        fault(mode);
        if (ws(&j, b, "x", 1) || wait(&j, UINT64_MAX) != 1 || j.result >= 0 || j.result == -1006 || release(&j)) FAIL(30);
        fault(0);
      }
      int keep = open(b, O_CREAT | O_WRONLY | O_TRUNC, 0600);
      if (keep < 0 || write(keep, "keep", 4) != 4 || close(keep)) FAIL(31);
      fault(mode);
      if (cs(&j, a, b) || wait(&j, UINT64_MAX) != 1 || j.result >= 0 || j.result == -1006 || release(&j)) FAIL(32);
      fault(0);
      fd = open(b, O_RDONLY);
      if (fd < 0 || read(fd, check, 5) != 4 || memcmp(check, "keep", 4) || close(fd)) FAIL(33);
      DIR *dir = opendir(argv[2]);
      if (!dir) FAIL(34);
      struct dirent *entry;
      while ((entry = readdir(dir)))
        if (strstr(entry->d_name, ".aftmp-")) FAIL(35);
      closedir(dir);
    }
    fault(3);
    init(&j);
    if (cs(&j, a, b) || wait(&j, UINT64_MAX) != 1 || j.result != -1005 || release(&j)) FAIL(38);
    fault(0);
    fd = open(b, O_RDONLY);
    if (fd < 0 || read(fd, check, 5) != 4 || memcmp(check, "keep", 4) || close(fd)) FAIL(39);
    init(&j);
    if (cs(&j, a, b) || wait(&j, 500000000ULL) != 1 || j.result != (int32_t)n || release(&j)) FAIL(40);
    fd = open(b, O_RDONLY);
    char check5[5];
    if (fd < 0 || read(fd, check5, 5) != 5 || memcmp(check5, "\0\1\2\3\4", 5) || close(fd)) FAIL(41);
  }
  // Allowed reads and copies while another program holds the source open for appending.
  int writer_fd = open(a, O_WRONLY | O_APPEND);
  if (writer_fd < 0 || write(writer_fd, "Z", 1) != 1) FAIL(42);
  init(&j);
  if (rs(&j, a, 0) != 0 || wait(&j, 500000000ULL) != 1 ||
      j.result != (int32_t)(n + 1) || j.length != n + 1 ||
      ((unsigned char *)(uintptr_t)j.data)[n] != 'Z' || release(&j)) FAIL(43);
  char cpath[512];
  snprintf(cpath, sizeof(cpath), "%s/copy", argv[2]);
  unlink(cpath);
  init(&j);
  if (cs(&j, a, cpath) != 0 || wait(&j, 500000000ULL) != 1 ||
      j.result != (int32_t)(n + 1) || release(&j)) FAIL(44);
  fd = open(cpath, O_RDONLY);
  char last = 0;
  if (fd < 0 || lseek(fd, -1, SEEK_END) != (off_t)n || read(fd, &last, 1) != 1 ||
      last != 'Z' || close(fd)) FAIL(45);
  unlink(cpath);
  if (close(writer_fd)) FAIL(46);
  // Allowed write while another descriptor has the target open for reading.
  fd = open(b, O_RDONLY);
  if (fd < 0) FAIL(47);
  init(&j);
  if (ws(&j, b, "live", 4) != 0 || wait(&j, 500000000ULL) != 1 || j.result != 4 || release(&j)) FAIL(48);
  if (close(fd)) FAIL(49);
  fd = open(b, O_RDONLY);
  if (fd < 0 || read(fd, check, 5) != 4 || memcmp(check, "live", 4) || close(fd)) FAIL(50);
  // Denied copy from a directory keeps the destination and returns a generic error, not ERR_IN_USE.
  init(&j);
  if (cs(&j, argv[2], b) != 0 || wait(&j, 500000000ULL) != 1 ||
      j.result >= 0 || j.result == -1006 || release(&j)) FAIL(51);
  fd = open(b, O_RDONLY);
  if (fd < 0 || read(fd, check, 5) != 4 || memcmp(check, "live", 4) || close(fd)) FAIL(52);
  DIR *leftover = opendir(argv[2]);
  if (!leftover) FAIL(53);
  struct dirent *left_entry;
  while ((left_entry = readdir(leftover)))
    if (strstr(left_entry->d_name, ".aftmp-")) FAIL(54);
  closedir(leftover);
  // Denied write to a directory returns a generic error, not ERR_IN_USE.
  init(&j);
  if (ws(&j, argv[2], "x", 1) != 0 || wait(&j, 500000000ULL) != 1 ||
      j.result >= 0 || j.result == -1006 || release(&j)) FAIL(55);
  if (ws(&j, b, (void *)1, 0x80000001u) >= 0 || j.op) FAIL(37);
  if (mkfifo(fifo, 0600))
    return 95;
  AsyncFileJob *stuck =
      mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (stuck == MAP_FAILED)
    return 96;
  init(stuck);
  char *path =
      mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (path == MAP_FAILED)
    return 97;
  strcpy(path, fifo);
  if (rs(stuck, path, 8) != 0)
    FAIL(20);
  if (mprotect(path, 4096, PROT_NONE))
    return 98;
  if (wait(stuck, 3000000ULL) != 0)
    FAIL(21);
  if (track) track(stuck->op);
  if (release(stuck) || stuck->op || stuck->data || stuck->length) FAIL(22);
  if (munmap(path, 4096) || munmap(stuck, 4096)) FAIL(23);
  int wfd = open(fifo, O_WRONLY);
  if (wfd < 0 || write(wfd, "x", 1) != 1 || close(wfd)) FAIL(24);
  if (freed) {
    unsigned long long end = mono_ms() + 5000;
    while (!freed() && mono_ms() < end) usleep(1000);
    if (!freed()) FAIL(25);
  }
  // The detached thread can still be returning from free. Keep the DSO mapped.
  unlink(fifo);
  unlink(a);
  unlink(b);
  return 0;
}
