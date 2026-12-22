# Publishing and deleting files

Import `std/storage/atomic_file.asm` as `atomic`. Emit `atomic.all_text` for
the implementation and its dependencies. PE executables also emit
`atomic.pe_iat`, `atomic.pe_idt` and `atomic.pe_rdata` in their import sections.
Use `atomic.text` alone if the root already emits the text of `std/fmt.asm`
and `std/os/{fs,vm,time}.asm`.

* `replace_file(path, data, len, deadline_ns)` publishes exactly `len` bytes.
  A null data pointer is valid only for an empty file.
* `delete_file(path, deadline_ns)` removes the file. An absent file is a success.

Paths are NUL-terminated native byte strings (ANSI paths on Windows). Use a
stable, trusted parent directory. This API does not provide confinement or
coordinate concurrent writers. The last successful replacement wins. For
Linux directory confinement, see `std/storage/atomic_publish.asm`.

Replacement creates an exclusive sibling, writes the entire payload, flushes
and closes it, then renames it over the destination. The replacement is a new
file: it does not copy permissions or metadata from the previous file. POSIX
creation mode is `0600` subject to umask. Linux also flushes the containing
directory after a change. Windows uses `MoveFileExA` with replace and write-through.

On Windows, `deadline_ns` is an absolute `std/os/time.clock_monotonic_ns()`
value. Add `1_000_000_000` nanoseconds for a one-second retry window. Zero
requests one immediate attempt. A reader without `FILE_SHARE_DELETE` can
cause either a sharing violation or access denied. Replace and delete retry
these errors at intervals of up to 10 ms. The deadline bounds retries; it
cannot interrupt disk I/O. Use `std/os/async_file.asm` for asynchronous jobs.

| Result | Meaning |
| --- | --- |
| `OK` (0) | Change completed or the file to delete was absent. |
| `ERR_INVALID` (-2) | Missing path or filename, invalid data pointer, or unsupported Windows stream path. |
| `ERR_TIMEOUT` (-3) | Windows sharing/access conflict persisted through the retry window. |
| `ERR_IO` (-1) | Allocation, creation, write, flush, close or publication failed. |
| `ERR_DURABILITY` (-4) | The Linux name change succeeded, but the directory flush could not be confirmed. Check the published state before retrying. |

Before publication, a failure leaves the old destination intact. Removal of
the private sibling on error is best effort. An interrupted process can leave
an unpublished sibling behind.

`bash tests/test_std_atomic_file.sh` checks all six ABI profiles, Linux x64 and
QEMU AArch64 and injects a short write followed by `EFBIG` on x64. The Windows
suite uses a separate reader process to test both timeout and recovery.
