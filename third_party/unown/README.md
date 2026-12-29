# Pinned Freestanding Unown Core Snapshot

This directory contains a reproducible, MIT-licensed snapshot of Unown's
freestanding L0/L1 QF_ABV + independent Model-Checker core embedded directly
into Sapphire (`src/compiler/verify/unown_solver.asm`).

- **Upstream commit:** `de40a0d37b9beeccd9dfcd63885129ec1526abd3` (see `UPSTREAM.toml`)
- **License:** MIT (see `LICENSE`)
- **Guarantees:** zero OS syscalls, zero global mutable state, caller-owned
  `SegAlloc` memory, 0-byte import, portable across all 6 ABIs and Ruby EXE1.

Verify the import rewrite, checksums and embedded regions from the Sapphire root with Python 3. No upstream checkout or network access is needed:

```sh
bash tools/sync_unown_snapshot.sh --check
```

Expect `unown snapshot checksums, identity and embedded modules OK`. On a mismatch, compare [the pins](UPSTREAM.toml) with [the embedded solver](../../src/compiler/verify/unown_solver.asm) before refreshing anything.

## Updating the Snapshot

```bash
bash tools/sync_unown_snapshot.sh --from /path/to/unown --commit REV
# refresh the embedded regions in src/compiler/verify/unown_solver.asm
bash tools/sync_unown_snapshot.sh --pin-embedded
bash tools/sync_unown_snapshot.sh --check
python3 tests/test_unown_snapshot.py
```

Sync reads upstream **git objects** at `REV` (default: the pinned `commit`), never
the work tree, so it is offline and byte-reproducible. The only transform is the
reversible rewrite of `import` lines to canonical workspace paths; every other
byte matches upstream. `UPSTREAM.toml` records the upstream SHA-256 of each file.

`--check` (offline, Python standard library only) proves:

1. `SHA256SUMS` lists exactly the synced files and matches their bytes.
2. Each snapshot file is the normalization of the pinned upstream bytes: the
   inverse rewrite hashes to `[upstream_sha256]` and re-normalizes identically.
3. The embedded identity string names `short_commit` exactly once.
4. The embedded `unown/abi/types.asm` region is reproduced byte-for-byte from the
   snapshot by the EXE1 flattening rule and matches `embedded_l0_sha256`.
5. The embedded L1 region has one section per module in pinned order. Each
   section's `@hydro-provenance` binds its `.hydro` input and `types.asm` to the
   BLAKE3 of the pinned upstream bytes. Its inputs equal the transitive imports,
   and every shared companion/std input digest is the same across sections.
6. The L1 region matches `embedded_sha256`. The six standard-library regions between L0 and L1 match `embedded_std_sha256`. All 13 dependency fingerprints, including single-consumer imports, match `producer_manifest_sha256`.

The latter two pins are independent of `--pin-embedded`. For a dependency update, review the flattened standard-library bytes and hash them from the first `// Pinned std/` header up to (excluding) the L1 marker. Compute the producer pin as SHA-256 of lines `BLAKE3_HEX  PATH\n` sorted by import path, once per producer. Use actual producer bytes, not consumer comments. The initial producers are from Sapphire `5fcc65ed`, reversing the snapshot import rewrite in the seven Unown assembly artifacts to restore `build/asm/unown/` and `unown/abi/`.

`--pin-embedded` rewrites both embedded digests only if all checks then pass;
otherwise `UPSTREAM.toml` is restored. After an upstream bump `--check` fails
closed until the embedded identity, regions and digests are refreshed.

Update the `unown-embedded (<short_commit>)` identity string in
`src/compiler/verify/unown_solver.asm`, then run the full bootstrap and
verification gates.

### Residual Trust

The L1 code bodies are pinned by digest, not regenerated: the recorded
`@hydro-tool` digest identifies only the Hydro version string, and the retired
`std/*.asm` inputs are checked against historical producer pins, not current
canonical `std/*.hydro`.

## Non-Circular Offline Bootstrap

Sapphire can be built completely offline without trusting embedded Unown to
certify itself:

```bash
# Build minimal compiler/checker WITHOUT embedded Unown:
make sapphire-noverify

# Build full self-hosted compiler (Stage-0 -> Stage-1 == Stage-2) offline:
make
```

The `sapphire-noverify` binary compiles with `-D SAPPHIRE_DISABLE_EMBEDDED_UNOWN=1`,
replacing the embedded solver with a fail-closed stub so proofs can be audited
using an independent external solver (`--solver /path/to/z3` or `--solver /path/to/unown`).
