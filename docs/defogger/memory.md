# Defogger memory-use diagnostics

Defogger's `memory` command accounts for a program's address-space metadata. It does not read target memory bytes, create a core or dump, attach a debugger, suspend the process, alter permissions, or perform any process-control operation.

## Commands

```text
defogger memory sample <pid> --address-space <2g|3g|4g>
defogger memory snapshot <pid> <out.maps>
defogger memory diff <before.maps> <after.maps> [--address-space <2g|3g|4g>]
```

- `sample` reads Linux `/proc/<pid>/maps` and prints metadata totals for a 32-bit address-space policy. The explicit policy is mandatory. A map ending above the selected upper bound is rejected rather than being reported under a smaller policy.
- `snapshot` reads the same procfs file without ptrace, signals, or suspension and saves it verbatim. The output is suitable as a portable diff input on any Defogger host.
- `diff` compares saved snapshots. With `--address-space` it also reports used categories, free space and the largest contiguous gap before and after the change. Without that option it prints only region and net deltas.

For a WOW64 target, use `defogger-windows.exe attach PID maps > before.maps` in `cmd.exe`. Take a second snapshot the same way, then compare the two files on a Defogger host with `--address-space 4g`. Use an ASCII-compatible encoding if redirecting from PowerShell. These are virtual address ranges. The largest gap is an upper bound on space available for an allocation; alignment and OS policy can reduce it.

`2g`, `3g`, and `4g` mean exclusive upper addresses `0x80000000`, `0xc0000000`, and `0x100000000`.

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
