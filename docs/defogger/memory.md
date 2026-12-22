# Defogger memory-use diagnostics

Defogger's `memory` command accounts for a program's address-space metadata. On Linux it does not read target memory bytes, create a core or dump, attach a debugger, suspend the process, alter permissions, or perform any process-control operation.

## Commands

```text
defogger memory sample <pid> --address-space <2g|3g|4g>
defogger memory snapshot <pid> <out.maps>
defogger memory diff <before.maps> <after.maps> [--address-space <2g|3g|4g>] [--top N] [--show-unchanged]
```

- `sample` requires an explicit 32-bit policy and rejects a map ending above it.
- `snapshot` reads `/proc/<pid>/maps` without ptrace, signals, or suspension and saves it verbatim.
- `diff` always prints before/after category summaries and per-kind grouped summaries. Free-space metrics use matching snapshot headers or an explicit policy; legacy headerless files report `unknown` free metrics when no policy is supplied.
- `--top N` displays the N largest absolute byte changes, with growth first on ties. `N` is positive decimal or `0x`-prefixed. All summaries cover the entire comparison. Unchanged rows are hidden by default; `--show-unchanged` includes them.

For a WOW64 target, the native Windows observer can also capture and compare snapshots itself, without WSL or another host:

```text
defogger.exe memory diff <before.maps> <after.maps> [--address-space <2g|3g|4g>] [--top N] [--show-unchanged]
defogger.exe memory snapshot <pid> <out.maps>
defogger.exe memory snapshot <pid> <out.maps> --interval <duration> [--count <n>]
defogger.exe memory interval <pid> <out.maps> --interval <duration> [--count <n>]
```

- `memory diff` uses the same portable `memory.hydro` parser, matching, accounting and report renderer as the host `defogger` CLI (both use the same `memory diff` entrypoint). For the same snapshot files and options its stdout and exit code are identical. Paths containing spaces may be double-quoted; an unterminated quote is rejected even after otherwise valid options. It performs no process access.
- `memory snapshot` opens the 32-bit WOW64 process with the same read-only query rights as `attach`, walks the target’s user address range with `VirtualQueryEx`, and captures the same maps-compatible rows as `attach PID maps` (including quoted paths and current labels). It reads process metadata for labels without suspending threads or modifying the target. Publication uses `std/storage/atomic_file.asm` `replace_file`: the complete snapshot is written to an exclusive sibling, flushed, and atomically renamed over the destination. A failed or sharing-conflicted publication leaves any previous destination file intact rather than truncating it; sharing conflicts retry for at most one second.
- `memory interval` is an alias of `memory snapshot ... --interval ...`; `watch` is also accepted. The first snapshot is written immediately and later snapshots follow the monotonic schedule. A plain output path writes `OUT` for snapshot 0 and `OUT.1`, `OUT.2`, ... for later snapshots. If the path contains `{n}`, `{i}`, or `%d`, that token expands to the zero-based snapshot index and no suffix is added.
- `--interval` takes a positive number of seconds by default. Suffixes `ms`, `s`, `m`, and `h` select a unit. Fractional seconds work down to millisecond resolution.
- `--count N` (alias `--iterations`) stops after exactly `N` snapshots for any positive 64-bit value, with no built-in upper cap. For `memory snapshot`, `--count 1` without `--interval` is also accepted. Without `--count`, interval snapshots continue until the target exits or the operator presses Ctrl-C.
- Cancellation and liveness are bounded: the interval wait sleeps in at most 50 ms slices, checking both the Ctrl-C cancellation flag and target liveness every slice, even for intervals such as `1h`. Target liveness is also checked while walking regions and immediately before publication. Ctrl-C stops cleanly with exit code 0 and never publishes a partial snapshot file. If the observed target exits, the command stops promptly with a nonzero status instead of waiting for the next interval.
- Exit codes match the portable diff behavior: `0` success, `1` file/parse/overlap/process/target-exit/publication/allocation failure, `2` invalid arguments (including unterminated quotes) or an address-space bound smaller than a snapshot map. `snapshot` and interval modes are silent on stdout; diagnostics go to stderr, and `memory diff` stdout stays byte-identical to the portable host command. A too-small bound names the smallest fitting `2g`, `3g`, or `4g` value, or reports that none fits.

The WOW64 observer enriches map names only from OS evidence and stays read-only. Image ranges are labelled with the full file path from a unique 32-bit loader entry in the target's PEB (`FullDllName`). Committed private ranges become `[heap]` when their allocation base is a registered heap base from the PEB `ProcessHeaps` array (or `ProcessHeap`), and `[stack]` when the entire range lies within a thread's TEB32 stack limit and base; thread TEBs are read with a Toolhelp thread snapshot, `OpenThread(THREAD_QUERY_INFORMATION)`, and `NtQueryInformationThread`. The observer never suspends threads, writes target memory, changes protections, or creates a debug object.

Missing or ambiguous evidence keeps the previous fallback labels. Image ranges without a unique matching loader entry stay `[image]` (for example the native 64-bit `wow64cpu.dll` helper, which is not in the 32-bit loader list), duplicate image bases or non-ASCII/control-containing DLL paths also fall back to `[image]`, and cyclic or incomplete loader-list traversal discards all loader-name evidence to preserve `[image]` rows. Loader entry/name spans (including `UNICODE_STRING.MaximumLength`) and heap-array spans are checked against the 32-bit address bound before any read; heap metadata is also checked against the queried committed readable region and read incrementally with no allocation sized by the untrusted heap count. Private ranges that are neither uniquely inside a thread stack nor matched to a registered heap base stay `[private]`; overlapping or duplicate thread stack ranges, additional heap segments, stack guard/reserved pages outside TEB limits, and failed, malformed or unreadable PEB/TEB/loader/heap queries therefore remain conservative. `[mapped]`, `[reserved]`, `[free]`, and all existing protection and range columns are unchanged. Memory and loader state can change during a walk; discard partial output on error.

These are virtual address ranges. The largest gap is an upper bound on space available for an allocation; alignment and OS policy can reduce it. `2g`, `3g`, and `4g` mean exclusive upper addresses `0x80000000`, `0xc0000000`, and `0x100000000`.

## Snapshot interchange

WOW64 snapshots include a header when Defogger can validate the target's
32-bit main image and read its `IMAGE_FILE_LARGE_ADDRESS_AWARE` flag. Windows
x64 allows 4 GiB with this flag or 2 GiB without it. If the PE header is
unavailable or invalid, the observer walks the low 4 GiB and omits the header.
`attach PID maps` keeps the plain mapping rows. An address-space policy is an
upper bound and does not guarantee the OS can allocate every free byte.

Use one mapping per line, optionally preceded by the producer's address-space header:

```text
# address-space 4g
start-end perms offset device inode optional-name
00400000-00401000 r-xp 00000000 00:00 0 [image]
```

- The optional first line is exactly `# address-space 2g`, `3g`, or `4g`. Duplicate, malformed, and mid-file policy headers are rejected. Matching headers are inferred automatically; an explicit `--address-space` overrides them. Without an override, differing headers are rejected.
- Old headerless files remain valid. Category and region-delta summaries are still computed, while `free` and `largest_free*` are `unknown` unless an explicit bound is supplied.
- `start` and `end` are hexadecimal and denote `[start,end)`.
- `perms` uses the standard four-character form, for example `r-xp` or `rw-p`.
- `offset`, `device`, and `inode` use the standard maps fields; `device` may contain `:`. The inode column is decimal, including the full `18446744073709551615` Linux value.
- The optional name may contain spaces and continues to end of line. CRLF and LF line endings are accepted.
- Special tags are `[heap]`, `[stack]`, `[private]`, `[mapped]`, `[image]`, `[reserved]`, and `[free]`. Other names are file-backed identities. `[reserved]` is separate from committed categories; `[free]` is excluded from used-region rows.

The parser accepts both Linux and Windows-sidecar records. Inputs are dynamically allocated and are not subject to a fixed region count.

## Accounting and diff semantics

All sizes are bytes. A bounded before/after line keeps the historical categories and appends:

```text
before private=... file=... stack=... heap=... reserved=... free=... committed=... used=... largest_free=... largest_free_below_2g=... largest_free_above_2g=...
```

`committed` excludes reserved ranges. `used` is the total occupied address
space, `committed + reserved`. The historical `file` total includes images and
mapped files; the per-kind rows separate them. WOW64 drive-qualified image
paths are counted as `image`. Each kind present in either snapshot gets a row:

```text
kind=heap before=4096 after=16384 change=12288 added=0 removed=0 grown=1 shrunk=0 unchanged=0 largest=12288
committed_net=81920 reserved_net=8192 net_basis=committed+reserved
```

`added` and `removed` count unmatched records. `grown` and `shrunk` count
resized records, and `largest` is the largest absolute change for that kind.
Detail rows include `old_addr` and `new_addr` (hexadecimal, or `-` when
absent). Use `new_addr` with `attach PID read ADDRESS LENGTH` on a live target
after verifying the region is still mapped and readable.

`net=` retains its historical meaning: `committed_net + reserved_net`.
A bounded comparison also prints `bounded_net`, equal to the change in used
space and the negative of the change in free space. On Linux, maps metadata
describes VMAs, not resident physical memory or the kernel's commit charge.

Diff identity uses permissions, file offset, region class, and name—not virtual address. Equal-size multisets are paired first, then remaining records in stable size/address order. Split/merge and repeated anonymous records are inherently ambiguous: no nearest-VA inference is performed. Matching and full ranking are O(n log n). The parser skips sorting ordered input, summary accounting is linear, and `--top K` ranks changes using a K-entry heap in the existing row array. Hidden unchanged rows use no detail storage.

A free hole is an inter-region gap within the selected bound, and explicit `[free]` ranges coalesce with adjacent gaps. `largest_free_below_2g` and `largest_free_above_2g` split the policy at `0x80000000`, so untouched upper address space cannot hide pressure below 2 GiB. Deltas use sign plus unsigned magnitude for the full u64 range.

All output is metadata-only. There are no memory bytes, page contents, stack dumps, symbolized target memory, or process-control facilities in this interface.
