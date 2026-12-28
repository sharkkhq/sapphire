# Cold compilation at `1597fa5c`

**Start with import hashing, not a rewrite of symbol lookup.** The two builds hashed 2.14 MB and 5.68 MB of inputs through scalar one-shot calls, but only 0.69 MB and 0.88 MB were distinct by content. The compiler's warm-cache fast path is not on these call sites. Layout retries are worth investigating for self-build, not GLYF. See [GLYF](cold-glyf.md) and [self-build](cold-self.md) for the evidence and limits.

[30-run benchmark](1597fa5c.json) and [cycle profile](1597fa5c-profile.json), clean `1597fa5c76cb89cffb0518b075ae9806b6ec8a82`, Ryzen 9 7950X, Linux 7.3.10-6-omarchy, `sysv_x64`, default profile, auto workers. This is not a qualification run. Cold means a fresh CLI with Sapphire caches disabled, not flushed OS page caches. No host cache eviction or CPU pinning. Compare on the same machine; small differences from the [previous series](README.md) are not evidence of a regression.

| Measurement | GLYF | Self-build |
|---|---:|---:|
| Wall median / p95 (ms) | 89.845 / 92.149 | 478.498 / 497.854 |
| Advisory goal (ms) | <25 | <100 |
| Median user / system (ms) | 67.790 / 21.681 | 408.523 / 72.628 |
| Peak child RSS (KiB) | 62,896 | 372,120 |
| Lowered / encoded functions | 473 / 473 | 1,160 / 1,160 |
| Output bytes | 327,680 | 2,936,264 |

`tools/bench_milestone5.py` removes the previous image, times startup through output and cache-report writing, then runs each image outside timing. All 60 cold samples reported disabled caches, zero image hits and zero function reuse. RSS includes pre-exec launcher pages. Medians are independent; do not sum them. Separate profiling runs below omit `--cache-report`.

## Follow-up at `7c5db156`

[30-run report](7c5db156.json) and [separate cycle sample](7c5db156-profile.json), same host and harness. Relative to `1597fa5c`, clean GLYF fell from 89.845 to **69.945 ms** (22.1%, p95 70.789 ms) and self-build from 478.498 to **420.692 ms** (12.1%, p95 424.326 ms). These are combined changes, not isolated speedups. Both cold workloads still miss their advisory goals. The GLYF image retained its original SHA-256; the new compiler reached a byte-identical fixed point.

- **Imports:** `tools/hydro/interop.asm` retains the exact input slice in each pending digest record. `tools/hydro/frontend.asm` skips settlement only for embedded semantic-only requests. Other callers settle before returning to provenance or graph consumers. No path-based equivalence, dependency suppression or persistent cache is involved. Neither new sample contained a mapped hashing hit; this does not prove zero hashing everywhere.
- **Names:** `src/lexer.asm` uses a reversible 32-bit key plus length for identifiers up to four bytes. Longer keys still require exact comparison. `src/core.asm` and `src/core_abi.asm` mask the final word at the first NUL instead of rereading its bytes. The page-edge path builds the same zero-padded word without crossing an unmapped boundary. For self-build, two five-run `perf stat` rounds per compiler on the same sources measured 4.955 billion user instructions before the tail change and 4.941 billion after.
- **Layout:** `src/core_emit.asm` reuses fixed data sizes after pass zero and addresses label records directly. It still revisits labels, alignment and branch reachability until convergence. The retry optimization does not eliminate passes.

Parsing and symbols now account for 994/2,428 mapped GLYF samples and 6,778/18,607 self-build samples. `hlex.tokenize` leads GLYF (245); `core_emit.assemble_file` leads self-build (1,305). The larger parsing share is not evidence of a slowdown: the denominator shrank. Reproduce with the benchmark and profile commands below on `7c5db156`; the GDB addresses remain specific to `1597fa5c`.

## Frontend reuse at `f4792e08`

[Before](f4792e08-before.json), [after](f4792e08.json), [candidate cycle sample](f4792e08-profile.json). Both compilers built the **same clean `f4792e08` sources**. The before binary's SHA-256 matches [the `7c5db156` report](7c5db156.json); `meta.git_rev` describes the input checkout, not the compiler. The harness ran 30 fresh CLI samples per workload, baseline first, on the same Ryzen host. These are combined changes, not an isolated cache speedup.

| Cold metric, before to after | GLYF | Self-build |
|---|---:|---:|
| Median ms | 69.066 to **60.218** (-12.8%) | 416.477 to **380.773** (-8.6%) |
| p95 ms | 70.413 to 65.971 | 421.899 to 389.846 |
| Peak child RSS, KiB | 62,240 to 71,612 | 373,144 to 405,124 |
| User instructions, five-run mean | 669,688,887 to 560,413,259 | 4,949,408,763 to 4,511,376,487 |
| User cycles, five-run mean | 246,854,010 to 199,404,783 | 1,862,648,684 to 1,676,698,122 |
| Hydro tokenizer calls, reuse off to on | 134 to 27 | 261 to 61 |
| Hydro bytes tokenized, reuse off to on | 2,551,546 to 575,205 | 7,155,502 to 1,903,228 |

**Tradeoff:** the compiler retains token slabs, backing bytes and imported interfaces until the outer parse unwinds, including on error. This costs about 9.2 and 31.2 MiB of peak RSS respectively. No persistent cache is needed. Every distinct Hydro byte sequence was tokenized once on these builds. This is not a promise for failed imports or incompatible contexts.

- `tools/hydro/interop_tokens.asm` buckets by length and requires exact byte equality. Sharing tokens does not share the importing directory, aliases or parser cursor. `tools/hydro/interop_iface.asm` checks the target and resolution settings, copies mutable tables for non-leaves and replays bindings in import order. Diagnostics, ambiguous assembly cycles and deep chains fall back to normal loading. Standalone Hydro still builds its own provenance.
- `src/core.asm` revalidates direct symbol indices against spelling identity, owner and kind. It still resolves aliases and synthesized names. `src/lexer.asm` uses one bounded punctuation lookup instead of a comparison chain. A two-keyword shortcut was rejected because it penalized other identifiers. `tools/hydro/parser.asm` shortens the common token and node access paths.
- The candidate profile attributes 585/1,935 and 5,107/16,909 mapped samples to parsing and symbols (30.2% each). `hlex.tokenize` accounts for 67 and 202 samples. The largest individual symbols are now `ir_regalloc.allocate_func` for GLYF and `core_emit.assemble_file` for self-build. The bucket definitions and single-run sampling caveats below still apply.

### Repeating the comparison

Save the `7c5db156` compiler as `.cache/pre-reuse`, then build `f4792e08` with `make`. Use the commands below serially. For hardware counters, repeat the `perf stat` loop below with `-e instructions:u,cycles:u` and each compiler. Compare both outputs byte-for-byte. Both compilers emitted the same 327,680-byte GLYF image and 2,940,488-byte compiler.

```bash
python3 tools/bench_milestone5.py --sapphire .cache/pre-reuse --workloads glyf_clean,compiler_self_build --runs 30 --json > .cache/bench-pre-reuse.json
python3 tools/bench_milestone5.py --runs 30 --json > .cache/bench-reuse.json
python3 tools/profile_release.py > .cache/profile-reuse.json
./sapphire build -t sysv_x64 --no-cache --map .cache/frontend.map src/sapphire.asm -o .cache/mapped
cmp sapphire .cache/mapped
```

For the last two rows only, run the **same candidate** in GDB with `SAPPHIRE_NO_HYDRO_IFACE=1`, then with that variable unset. Run each of the two `--no-cache` commands from the `perf stat` loop once per mode. Break on the `hlex.tokenize` address from `.cache/frontend.map`. At every entry on `sysv_x64`, read `tools/hydro/defs.asm`'s pinned `State.src_ptr` and `State.src_len` (little-endian 64-bit values at `$r15+24` and `$r15+32`). Collect exactly that many bytes from the pointer. Compare the number and summed lengths of the byte strings with those of their exact Python `set`, not a set of paths. Check that both modes produce identical images. Never time these debugger runs.

`tests/test_hydro_iface_reuse.sh` compares images and diagnostics in both modes, including equal source in different directories, same-length unequal leaves, import order, depth and cycles. The three host contract checks passed. One cached identity sweep also flagged `build/sapphire_fuzz`'s AArch64 map. The mismatch did not reproduce with fresh outputs: both direct `--no-cache` builds produced SHA-256 `466210533b7a38e1f59a7eb801b84338baf63078eb9163242af1ee28bac93665` for the map. The uncached identity sweep (`tools/identity_sweep.py --no-cache`) reported three shared expectation failures (`cli/no_args`, `build/gpu_adreno_3d_raytrace`, `check/defogger_main`), with no old/new differences in status, streams or artifacts. This is not release qualification.

## Layout retry plan after `4203f49e`

Self-build has 746,267 statements and five layout passes. Pass 0 now records only statements whose size or padding can change: alignment, `padto`, reserves, labels before reserves, uncached instructions and relaxable branches. Each record includes the size of the fixed run before it. Later passes skip a run when its first offset has not changed. Otherwise they walk it in order, so labels and reads of `$` see the same values as before. The branch list removes widened branches and stores private-label IDs inline. On the same Ryzen host, 20 `perf stat` runs of private builds of `4203f49e`, without and with these changes, gave 3,584.5 to 3,552.4 million user instructions (-0.9%), 1,467.9 to 1,457.8 million cycles (-0.7%) and 330.5 to 327.9 ms. `assemble_file` dropped from 7.6% to 6.6% of cycle samples. GLYF did not change measurably. Both compilers produced identical bytes, diagnostics and exit codes on 3,148 builds across `sysv_x64`, `win64_x64`, `darwin_x64`, `x86` and `aapcs64`.

A prototype that also deferred statement offsets until convergence was slower. It removed sequential prefetching, so each planned record and label fetch missed cache. Passes 1 and 2 still move almost every offset, so writing statement records remains the main retry cost.

## Cold compilation at `15aa09a7`

[Before](15aa09a7-before.json) and [after](15aa09a7.json) use the same clean `8ba854ae` input checkout on the Ryzen 9 7950X. `meta.git_rev` identifies the inputs; `meta.sapphire_sha256` identifies the compiler. Run `python3 tools/bench_milestone5.py --sapphire /absolute/path/to/compiler --workloads glyf_clean,compiler_self_build --runs 30 --json` there, first with the original compiler and then with the `15aa09a7` fixed point. Both workloads use fresh processes with caches disabled. The images matched byte-for-byte (327,680 and 2,940,488 bytes). These are combined results, not isolated estimates or release qualification.

| Before to after | GLYF | Self-build |
|---|---:|---:|
| Median ms | 59.961 to **51.070** (-14.8%) | 385.228 to **329.258** (-14.5%) |
| p95 ms | 64.480 to 52.792 | 402.549 to 335.349 |
| Peak child RSS, KiB | 72,736 to 58,504 | 403,948 to 363,412 |
| User instructions, five-run mean | 560,731,331 to 475,661,382 | 4,512,584,215 to 3,546,153,661 |

Hydro now verifies each graph once, uses stack scratch for small graphs, and reuses the four IR arrays within one module after copying out each function's cost summary. The allocator revisits a block only when a successor's live-in changed since the preceding visit. Qualified symbol hits still validate module and name identity. String comparisons reject mismatched prefixes before saving registers. GC folds assertion boundaries into the signed statement map instead of building a second array. Serial builds no longer discover spans when there is nothing to cache or schedule.

With `--workloads compiler_self_build -j 4 --runs 7`, the median fell from [1,231.211 ms](15aa09a7-j4-before.json) to [331.689 ms](15aa09a7-j4.json). Workers persist across jobs in a batch, not across compilations. This removes the fork-per-function penalty but does not beat the serial path. Hydro lowering and allocation still run serially: they share module state and publish symbols, plans and diagnostics in source order. The compact retry plan does not shrink the canonical 120-byte statement record.

The [separate cycle profile](15aa09a7-profile.json) uses `15aa09a7` sources so its map matches the running compiler. `core_emit.assemble_file` and `x86_enc.encode_stmt` lead self-build (1,259 and 1,046 of 14,896 mapped samples); register selection and allocation lead GLYF (87 and 72 of 1,741). Small differences in sample counts are not reliable speedup estimates.

## Statement storage and serial allocation at `ed3073ae`

The [baseline](ed3073ae-before.json) is the `14461452` compiler; the [candidate](ed3073ae.json) is the `ed3073ae` fixed point. Both compiled the same clean `ed3073ae` sources on the Ryzen 9 7950X. Repeat the 30-run command above, candidate first. The compiler and GLYF images matched byte-for-byte.

| Cold workload | Median before / after (ms) | p95 before / after (ms) | Peak RSS before / after (MiB) |
|---|---:|---:|---:|
| Self-build | 323.782 / 317.712 | 328.951 / 323.319 | 354.0 / 343.5 |
| GLYF | 50.207 / 48.472 | 51.745 / 50.902 | 56.2 / 54.8 |

Statement records now occupy 112 rather than 120 bytes. Register pressure starts from each block's live-out set and changes only when operand membership changes. Token addressing, identifier probes and module-alias hashing also changed. These are combined measurements. An earlier baseline-first run on `62f9bec2` before the frame overflow guard gave 324.734 / 317.765 ms for self-build but 48.751 / 49.102 ms for GLYF. The GLYF difference is not consistent across runs.

Hydro lowering remains serial. `src/compiler/ir/direct_stmt.asm` reuses one IR graph per context, then defines labels, emits statements and records costs in source order. Parallelizing that loop directly would share mutable storage and change symbol or diagnostic ordering. The existing workers encode already laid-out spans.

## Where CPU time goes at `1597fa5c`

Median compiler-thread CPU ms across five GDB runs. These are **intervals between events**, not exclusive function times. The first includes recursive imports, parsing, Hydro work and link-plan completion. The second includes portable checks, scratch release and statement preparation. The last stops at entry to `sys.write_file`; startup, final write and teardown are outside the span. Debug traps perturb measurements; tiny intervals are not precise optimization estimates.

| Interval in `src/core_emit.asm` | GLYF | Self-build |
|---|---:|---:|
| `assemble_file` to `ext.validate_port_checks` | 81.904 | 346.127 |
| Validation to `core_opt.run_opt` | 1.889 | 36.461 |
| Optimization to first layout | 0.005 | 0.019 |
| First layout to `direct_lower.schedule_functions` | 2.789 | 66.856 |
| Scheduling through image preparation to write | 1.348 | 21.885 |
| Entire observed span | 87.919 | 470.468 |

`perf stat` 7.3.7-1, five-run means, user mode, all six events scheduled 100%. Generic cache events are PMU-specific; do not interpret them as L1 misses or use them to attribute stalls to a particular table.

| Event | GLYF | Self-build |
|---|---:|---:|
| Cycles | 357,000,642 | 2,177,580,374 |
| Instructions | 1,326,615,157 | 6,715,127,214 |
| Cache references | 15,230,375 | 115,241,692 |
| Cache misses | 513,105 | 4,888,054 |
| Branches | 164,571,333 | 1,157,219,774 |
| Branch misses | 2,174,599 | 10,593,744 |

`tools/profile_release.py` separately sampled one run per workload every 100,003 user cycles. It matched the symbol map's self-build byte-for-byte to the running compiler. Each IP goes to the nearest preceding symbol and one module-based bucket. These shares overlap the **time intervals above**, not each other. They omit kernel work and waits; do not multiply by wall time. A helper's own samples exclude callees. No output I/O samples does not mean free writes.

| Mapped sample share | GLYF | Self-build |
|---|---:|---:|
| Parsing and symbols | 27.82% | 31.58% |
| Hashing | 30.40% | 13.71% |
| Lowering and IR checks | 12.84% | 12.46% |
| Register allocation | 10.71% | 10.56% |
| Encoding | 6.79% | 9.96% |
| Layout and emission | 4.67% | 10.46% |
| Source loading | 1.42% | 0.68% |
| Other | 5.34% | 10.59% |
| Mapped / unmapped samples | 3,724 / 67 | 22,033 / 239 |

## Reproduce

From a clean, built checkout of `1597fa5c` on Linux x86-64, run the following **serially**. Keep results outside tracked paths. Use the Markdown file from this documentation revision for `DOC`.

```bash
D=$(mktemp -d)
export D
python3 tools/bench_milestone5.py --runs 30 --json > "$D/bench.json"
python3 tools/profile_release.py > "$D/profile.json"
for w in glyf self; do
  if [ "$w" = glyf ]; then set -- --prune tools/glyf/main.asm
  else set -- --no-legacy-hydro-text src/sapphire.asm; fi
  perf stat -r 5 -x, -e cycles:u,instructions:u,cache-references:u,cache-misses:u,branches:u,branch-misses:u -- ./sapphire build -t sysv_x64 --no-cache "$@" -o "$D/$w"
done
cmp sapphire "$D/self"
sha256sum sapphire "$D/glyf"
sed -n '/^```python$/,/^```$/p' "$DOC" | sed '1d;$d' > "$D/trace.py"
gdb -nx -batch-silent ./sapphire -ex "source $D/trace.py" > "$D/trace.json"
```

### Phase and volume probe

This GDB 18.1 probe is **specific to the measured binary**. `0x4a2742` is the return site of the layout-loop reset in `src/core_emit.asm`, not the shared reset helper (also called thousands of times during parsing). Re-resolve it before profiling another revision. It records CPU time charged to the compiler thread from Linux `schedstat`, excluding time stopped. Mapping and hash breakpoints run separately from phase timing. Each run must reproduce the corresponding `perf stat` image.

For each `cpu` row sequence, subtract successive timestamps (ns), grouping from first `layout` to `schedule` for total layout. Take medians **after** subtraction. For `volume`, sum argument bytes by entry name. `hsys.mmap_anon` calls `sys.mmap_anon` after rounding and adding overhead (`src/host/hydro_rt.asm`); **do not add these totals**. These are cumulative requests, not live allocations, physical pages, remaps or individual arena allocations. Hash rows contain implementation, byte length, return address and SHA-256 of the input. Count one length per distinct digest for the content comparison; it measures repetition, not permissible reuse. Return sites `0x47072a` and `0x471810` map to `interop.load_hydro_import` and `interop.load_asm_import` respectively.

```python
import gdb, hashlib, json, os
from pathlib import Path

root = Path(os.environ['D'])
if hashlib.sha256(Path('sapphire').read_bytes()).hexdigest() != 'ab683555b371f596935562c6e071b0e5f84b015736ddff19326b8a500f4862ca':
    raise RuntimeError('resolve probe addresses for this compiler first')
gdb.execute('set disable-randomization off')
gdb.execute('set confirm off')
phases = {0x4a2278: 'assemble', 0x4e88df: 'validate', 0x54f3b0: 'optimize',
          0x4a2742: 'layout', 0x48db54: 'schedule', 0x401a2e: 'write'}
volume = {0x4011d0: 'sys.mmap_anon', 0x405028: 'hsys.mmap_anon',
          0x6b4772: 'scalar', 0x6b53a1: 'avx2'}
report = {}
for mode, hooks, runs in [('cpu', phases, 5), ('volume', volume, 1)]:
    stops = [gdb.Breakpoint(f'*{pc}', internal=True) for pc in hooks]
    for name, args in [('glyf', '--prune tools/glyf/main.asm'),
                       ('self', '--no-legacy-hydro-text src/sapphire.asm')]:
        samples = report.setdefault(name, {})[mode] = []
        for _ in range(runs):
            out = root / 'out'
            out.unlink(missing_ok=True)
            gdb.execute(f'run build -t sysv_x64 --no-cache {args} -o "{out}"', to_string=True)
            proc = gdb.selected_inferior()
            rows = []
            while proc.pid:
                event = hooks[int(gdb.parse_and_eval('$pc'))]
                if mode == 'cpu':
                    rows.append([event, int(Path(f'/proc/{proc.pid}/schedstat').read_text().split()[0])])
                else:
                    arg = int(gdb.parse_and_eval('$rdi'))
                    if event.endswith('mmap_anon'):
                        rows.append([event, arg])
                    else:
                        size = int(gdb.parse_and_eval('$rsi'))
                        site = int.from_bytes(proc.read_memory(int(gdb.parse_and_eval('$rsp')), 8), 'little')
                        rows.append([event, size, hex(site), hashlib.sha256(proc.read_memory(arg, size)).hexdigest()])
                gdb.execute('continue', to_string=True)
            if out.read_bytes() != (root / name).read_bytes():
                raise RuntimeError('image mismatch')
            samples.append(rows)
    for stop in stops:
        stop.delete()
with os.fdopen(1, 'w', closefd=False) as stream:
    json.dump(report, stream)
```
