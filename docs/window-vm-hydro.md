# Hydro window deadlines and W^X callbacks

## Window readiness (`std/os/window.hydro`)

Importing emits zero bytes. Emit `window.text`; on Windows also emit
`window.iat`, `window.idt`, and `window.rdata`. `Window`, `Config`, `Queue`,
`Event`, `Surface`, and `Damage` are the canonical ABI types. The caller owns
window/backend storage and event queues; `init` only attaches them, while
`open` performs the native lifecycle and `close` releases the native window.

`now()` is monotonic nanoseconds. `after(duration)` saturates; `earlier(a,b)`
selects the earlier finite deadline (zero means no deadline). `wait(win,d)`
returns `1` for readiness and `0` at expiry; `wait_pair(pair,d)` returns
`FIRST=1`, `SECOND=2`, `BOTH=3`, or `0`. `pair_init` binds two independent
windows to a caller-owned `Pair`; no poller is opened. The same Linux fd is
polled once and reported as `BOTH`. Win32 and macOS share a native UI message
loop, so paired OS readiness is `BOTH`; queued events are checked separately.
Linux supports both Wayland and X11 without exposing native fd layouts.

Waits do not consume ready input: call `pump` to dispatch native input and
`next_event` to drain canonical events. An already queued event wins even with
an expired deadline; expired waits still probe descriptors once without
blocking. A finite wait never spins and does not sleep through ready input.
Negative window errors are `INVALID=-1`, `UNSUPPORTED=-2`, `CLOSED=-3`, and
`IO=-5`; Linux interruptions return `INTERRUPTED=-4` (retryable), and invalid
OS descriptors return `-9`. Descriptor hangup without readable input returns
`CLOSED`; readable data plus hangup is still readiness.

## JIT lifetimes (`std/os/vm.hydro`)

Importing emits zero bytes. Emit `vm.text`; on Windows also emit `vm.iat`,
`vm.idt`, and `vm.rdata`. The caller owns `Slab` and the mapping. Call `init`
only on fresh storage or after `release`; never reset a live owner. `alloc`
returns a page-aligned, writable mapping, or `INVALID=-22`, `NOMEM=-12`, or
`UNSUPPORTED=-95`. The native allocator reports no errno; failed allocation
is `NOMEM`. The requested size is retained through `release`; it must not be
changed. Linux/Windows round to 4 KiB; Darwin ARM64 rounds to 16 KiB and
requires non-null libSystem JIT procs with both callback addresses populated.
Darwin x64 is deliberately unsupported: it has no strict W^X transition.

Write only through `code` while `writable` is true. `seal` transitions RW to
RX and synchronizes the instruction cache (AArch64 Linux: `dc cvau`, `ic ivau`,
barriers and `isb`; Windows: `FlushInstructionCache`; Darwin ARM64: libSystem
write protection and `sys_icache_invalidate`). `write_begin` returns to RW;
re-seal after modifications. No RWX fallback is attempted. Darwin ARM64 uses
its `MAP_JIT` hardware W^X mechanism, not an RWX fallback. Failed protection
returns the native negative errno (Linux) or `DENIED=-13` for native platforms
that report only generic failure; state is unchanged. `release` unmaps and
clears the descriptor; an error leaves it live so release can be retried.

`CallbackFn = function(*u8, u64): u64`; `register` borrows an ordinary entry
and context, and `register_code` borrows a sealed slab at an aligned offset
(4 bytes on AArch64). `invoke` returns `(0, result)` or `(INVALID, 0)` for a
null/empty slot. The mapping and context must outlive registered callbacks;
release must not race callback execution. A failed transition or a writable
slab must not be executed. A callback may be explicitly cleared with `nil`.
