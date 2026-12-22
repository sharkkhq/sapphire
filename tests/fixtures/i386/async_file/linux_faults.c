// Only the library under test uses these link-time wrappers.
#include <errno.h>
#include <stdatomic.h>
#include <stdint.h>
#include <unistd.h>

static int mode;
static _Atomic uintptr_t tracked;
static atomic_int freed;
void set_fault(int value) { mode = value; }
void track(uintptr_t op) { tracked = op; }
int was_freed(void) { return freed; }

ssize_t __real_write(int fd, const void *data, size_t n);
int __real_close(int fd);
int __real_rename(const char *src, const char *dst);
void __real_free(void *p);

ssize_t __wrap_write(int fd, const void *data, size_t n) {
  return mode == 1 ? 0 : __real_write(fd, data, n);
}
int __wrap_close(int fd) {
  int rc = __real_close(fd);
  if (mode != 2) return rc;
  errno = EIO;
  return -1;
}
int __wrap_rename(const char *src, const char *dst) {
  if (mode != 3) return __real_rename(src, dst);
  errno = EACCES;
  return -1;
}
void __wrap_free(void *p) {
  int match = p && (uintptr_t)p == tracked;
  __real_free(p);
  if (match) freed = 1;
}
