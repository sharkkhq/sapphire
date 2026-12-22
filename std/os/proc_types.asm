// Shared ABI of the detached process API. No emitted regions.
module_version 1, 0, 0

DETACHED_NOT_IN_JOB = 0
DETACHED_IN_RESTRICTIVE_JOB = 2
DETACHED_IN_BREAKAWAY_JOB = 3
DETACHED_STDIO_INHERIT = 1 << 0

// Caller-owned detached process result. `status` is a DETACHED_* value;
// `pid` is the child pid on success, `session` is its POSIX session id (or 0).
struct DetachedProc, layout=c
	handle:   u64
	pid:      u64
	session:  u64
	status:   u32
	exit_code: u32
	reserved0: u64
	reserved1: u64
end
assert DetachedProc.SIZE == 48

struct DetachedSpawn, layout=c
	path:      ptr
	argv:      ptr
	env:       ptr
	cwd:       ptr
	stdin_h:   u64
	stdout_h:  u64
	stderr_h:  u64
	flags:     u32
	reserved:  u32
end
assert DetachedSpawn.SIZE == 64
