# Defogger memory-use diagnostics

Defogger's `memory` command accounts for a program's address-space metadata. On Linux it does not read target memory bytes, create a core or dump, attach a debugger, suspend the process, alter permissions, or perform any process-control operation.

## Commands

```text
defogger memory sample <pid> --address-space <2g|3g|4g>
defogger memory snapshot <pid> <out.maps>
defogger memory diff <before.maps> <after.maps> [--address-space <2g|3g|4g>]
```

- `sample` reads Linux `/proc/<pid>/maps` and prints metadata totals for a 32-bit address-space policy. The explicit policy is mandatory. A map ending above the selected upper bound is rejected rather than being reported under a smaller policy.
- `snapshot` reads the same procfs file without ptrace, signals, or suspension and saves it verbatim. The output is suitable as a portable diff input on any Defogger host.
- `diff` compares saved snapshots. With `--address-space` it also reports used categories, free space and the largest contiguous gap before and after the change. Without that option it prints only region and net deltas.

For a WOW64 target, the native Windows observer can also capture and compare snapshots itself, without WSL or another host:

```text
defogger-windows.exe memory diff <before.maps> <after.maps> [--address-space <2g|3g|4g>]
defogger-windows.exe memory snapshot <pid> <out.maps>
defogger-windows.exe memory snapshot <pid> <out.maps> --interval <duration> [--count <n>]
defogger-windows.exe memory interval <pid> <out.maps> --interval <duration> [--count <n>]
```

- `memory diff` uses the same portable `memory.hydro` parser, matching, accounting and report renderer as the host `defogger` CLI (both call `diff_files`). For the same snapshot files and options its stdout and exit code are identical. Paths containing spaces may be double-quoted; an unterminated quote is rejected even after otherwise valid options. It performs no process access.
- `memory snapshot` opens the 32-bit WOW64 process with the same read-only query rights as `attach`, walks the low 4 GiB with `VirtualQueryEx`, and captures the same maps-compatible rows as `attach PID maps` (including quoted paths and current labels). It reads process metadata for labels without suspending threads or modifying the target. Publication uses `std/storage/atomic_file.asm` `replace_file`: the complete snapshot is written to an exclusive sibling, flushed, and atomically renamed over the destination. A failed or sharing-conflicted publication leaves any previous destination file intact rather than truncating it; sharing conflicts retry for at most one second.
- `memory interval` is an alias of `memory snapshot ... --interval ...`; `watch` is also accepted. The first snapshot is written immediately and later snapshots follow the monotonic schedule. A plain output path writes `OUT` for snapshot 0 and `OUT.1`, `OUT.2`, ... for later snapshots. If the path contains `{n}`, `{i}`, or `%d`, that token expands to the zero-based snapshot index and no suffix is added.
- `--interval` takes a positive number of seconds by default. Suffixes `ms`, `s`, `m`, and `h` select a unit. Fractional seconds work down to millisecond resolution.
- `--count N` (alias `--iterations`) stops after exactly `N` snapshots for any positive 64-bit value, with no built-in upper cap. For `memory snapshot`, `--count 1` without `--interval` is also accepted. Without `--count`, interval snapshots continue until the target exits or the operator presses Ctrl-C.
- Cancellation and liveness are bounded: the interval wait sleeps in at most 50 ms slices, checking both the Ctrl-C cancellation flag and target liveness every slice, even for intervals such as `1h`. Target liveness is also checked while walking regions and immediately before publication. Ctrl-C stops cleanly with exit code 0 and never publishes a partial snapshot file. If the observed target exits, the command stops promptly with a nonzero status instead of waiting for the next interval.
- Exit codes match the portable diff behavior: `0` success, `1` file/parse/overlap/process/target-exit/publication/allocation failure, `2` invalid arguments (including unterminated quotes) or an address-space bound smaller than a snapshot map. `snapshot` and interval modes are silent on stdout; diagnostics go to stderr, and `memory diff` stdout stays byte-identical to the portable host command.

The WOW64 observer enriches map names only from OS evidence and stays read-only. Image ranges are labelled with the full file path from a unique 32-bit loader entry in the target's PEB (`FullDllName`). Committed private ranges become `[heap]` when their allocation base is a registered heap base from the PEB `ProcessHeaps` array (or `ProcessHeap`), and `[stack]` when the entire range lies within a thread's TEB32 stack limit and base; thread TEBs are read with a Toolhelp thread snapshot, `OpenThread(THREAD_QUERY_INFORMATION)`, and `NtQueryInformationThread`. The observer never suspends threads, writes target memory, changes protections, or creates a debug object.

Missing or ambiguous evidence keeps the previous fallback labels. Image ranges without a unique matching loader entry stay `[image]` (for example the native 64-bit `wow64cpu.dll` helper, which is not in the 32-bit loader list), duplicate image bases or non-ASCII/control-containing DLL paths also fall back to `[image]`, and cyclic or incomplete loader-list traversal discards all loader-name evidence to preserve `[image]` rows. Loader entry/name spans (including `UNICODE_STRING.MaximumLength`) and heap-array spans are checked against the 32-bit address bound before any read; heap metadata is also checked against the queried committed readable region and read incrementally with no allocation sized by the untrusted heap count. Private ranges that are neither uniquely inside a thread stack nor matched to a registered heap base stay `[private]`; overlapping or duplicate thread stack ranges, additional heap segments, stack guard/reserved pages outside TEB limits, and failed, malformed or unreadable PEB/TEB/loader/heap queries therefore remain conservative. `[mapped]`, `[reserved]`, `[free]`, and all existing protection and range columns are unchanged. Memory and loader state can change during a walk; discard partial output on error.

These are virtual address ranges. The largest gap is an upper bound on space available for an allocation; alignment and OS policy can reduce it. `2g`, `3g`, and `4g` mean exclusive upper addresses `0x80000000`, `0xc0000000`, and `0x100000000`.

## Snapshot interchange

Use one mapping per line, with `/proc/maps`-style ASCII columns:

```text
start-end perms offset device inode optional-name
00400000-00401000 r-xp 00000000 00:00 0 [image]
```

- `start` and `end` are lowercase ASCII hexadecimal and denote `[start,end)`.
- `perms` uses the standard four-character form, for example `r-xp` or `rw-p`.
- `offset`, `device`, and `inode` use the standard maps fields; `device` may contain `:`.
- The optional name may contain spaces and continues to end of line. CRLF and LF line endings are accepted.
- The inode column is decimal, including the full `18446744073709551615` Linux value. Addresses and offsets are hexadecimal.
- `[`name`]` tags recognized specially are `[heap]`, `[stack]`, `[private]`, `[mapped]`, `[image]`, `[reserved]`, and `[free]`.
- Other names are file-backed identities. `[reserved]` is reported in its own used category, never as file space. `[free]` explicitly denotes a free range in a Windows snapshot and is excluded from used-region diff rows.

The parser accepts both Linux and Windows-sidecar records in this common format. Inputs are dynamically allocated and are not subject to a fixed region count.

## Accounting and diff semantics

Totals are bytes, not pages. Categories are `private`, `file`, `stack`, `heap`, `free`, and `largest_free` (largest contiguous free hole). A free hole is an inter-region gap within the selected explicit bound; an explicit `[free]` range is also counted as free. Reserved, private, image, mapped, file, stack, and heap ranges are all used, although they may be reported in separate totals.

Diff identity groups use permissions, file offset, region class, and name—not virtual address. This makes comparison insensitive to ASLR/VA rebasing. Within each identity group, equal-size multisets are paired first, then remaining records are paired in stable size/address order. Split/merge and repeated anonymous records are inherently ambiguous: no nearest-VA inference is performed, and output represents the deterministic conservative pairing rather than inventing a unique mapping lifecycle. Sorting and grouping are O(n log n), including 16k repeated records.

Each unmatched old range is a negative delta and each unmatched new range is a positive delta. Deltas and `net` use sign plus unsigned magnitude, so the complete `0..2^64-1` range is representable without signed overflow. Rows are ranked growth first, with stable identity and address tie-breakers. Explicit `[free]` records are omitted from used-region rows. A bounded diff prints full before/after category totals and `bounded_net`; `bounded_net == after_used - before_used == before_free - after_free`.

All output is metadata-only. There are no memory bytes, page contents, stack dumps, symbolized target memory, or process-control facilities in this interface.
