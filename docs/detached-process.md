# Detached processes

`std/os/proc.asm` exposes a caller-owned descriptor for starting a process that
is not tied to the launching session or Windows job:

```c
struct DetachedSpawn {
    path, argv, env, cwd;
    stdin_h, stdout_h, stderr_h;
    flags;
}
struct DetachedProc {
    handle, pid, session, status, exit_code;
}
```

Use the shared layouts in `std/os/proc_types.asm` via `std/os/proc.asm`; pseudocode above shows the
meaning rather than FFI syntax.

- `detached_query(out)` reports current policy. `DETACHED_NOT_IN_JOB` means there
  is no Windows job (also returned on Linux), and `DETACHED_IN_BREAKAWAY_JOB`
  means a Windows job allows breakaway or silent-breakaway policy.
  `DETACHED_IN_RESTRICTIVE_JOB` means a child cannot be made independent.
- `spawn_detached(opts, out)` returns the positive child PID on success. POSIX
  errors are negative `errno` values. Windows errors are negative Win32 error
  codes. It never retries without breakaway after a denied request.
- `detached_close(out)` releases a successful Windows process handle. It is a
  no-op for POSIX. The caller remains responsible for process liveness and any
  service-specific restart/supervision policy.

## Linux

The child calls `setsid`, applies optional `cwd`, redirects standard descriptors
0/1/2 to `/dev/null` unless `DETACHED_STDIO_INHERIT` is set, closes every other
nonstandard descriptor, and then executes `path` with `argv` and `env`. The
CLOEXEC exec-error writer is relocated above fd 2 before standard I/O duplication.
Pipe reads/writes and failure reaping retry `EINTR`, and a complete 4-byte message
is required; success is reported only after `execve` closes the pipe. A failed
setup child is synchronously reaped. A successful launch remains a direct child.
While the parent lives it must reap exited children with `wait4` or arrange for
automatic reaping. The reported session equals the PID. Descriptor cleanup uses
Linux `close_range` (5.9+); unsupported kernels report the syscall error.
No Linux cgroup, systemd, or service
manager can be escaped by this API: callers requiring survival across such a
manager must use that manager's service policy.

## Windows x64

`detached_query` checks the current process job and queries job limit flags. If
only silent breakaway is allowed, launch follows that OS policy without adding a
false `CREATE_BREAKAWAY_FROM_JOB`. If explicit breakaway is allowed, the flag is
added. If the job is restrictive, `spawn_detached` returns
`-ERROR_ACCESS_DENIED` without a normal-spawn fallback. A `CreateProcessA`
failure is returned as its negative `GetLastError` value.

On Windows, `path` is the writable ANSI command line, `argv` is reserved/ignored,
`env` is the Windows environment block, and `cwd` is the current directory.
Standard handles are inherited only when `DETACHED_STDIO_INHERIT` is set; the
three supplied handle values are installed in `STARTUPINFOEXA` and constrained
with `PROC_THREAD_ATTRIBUTE_HANDLE_LIST`, so unrelated inheritable handles are
not copied. At least one of the three handles must be nonzero. The implementation
uses `CREATE_SUSPENDED`, verifies the new process is not in a job, and only then
resumes it. Any failed verification terminates and closes the child without a
fallback start. The initial thread handle is closed. The process handle is stored
in `DetachedProc`; a successful caller must eventually wait on it and pass it to
`detached_close`. Close returns zero on success or a negative Win32 error and
preserves the handle on failure.

Windows ARM64 currently returns `-ERROR_NOT_SUPPORTED` for query/spawn instead
of claiming independence. The macOS implementation exposes the query but
returns `-ENOSYS` for spawn because this raw-syscall backend does not provide an
exec-error handshake. Neither target silently falls back.

## Tests and native VM fixture

```sh
./sapphire build -t win64_x64 tests/windows/detached.asm \
  -o issue_291_win64_x64.exe
```

Run `issue_291_win64_x64.exe` in a native Windows VM. The fixture first verifies a
normal detached start. It then assigns itself to a job with default restrictive
flags and requires `detached_query` to report the restriction and
`spawn_detached` to return exactly `-5` (`ERROR_ACCESS_DENIED`). If the fixture
was already started in a restrictive job, it performs only that denial test.
The fixture exits 0 on success and 10–19 on specific failures.

The full focused suite is:

```sh
bash tests/test_std_proc_detached.sh
```

It performs native Linux execution, PID/session checks, cwd and stdio checks,
exec failure synchronization, six-ABI zero-byte import and contract checks,
and builds the PE fixture.
