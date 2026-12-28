# Pinned Freestanding Unown Core Snapshot

This directory contains a reproducible, MIT-licensed snapshot of Unown's
freestanding L0/L1 QF_ABV + independent Model-Checker core embedded directly
into Sapphire (`src/compiler/verify/unown_solver.asm`).

- **Upstream commit:** `de40a0d37b9beeccd9dfcd63885129ec1526abd3` (see `UPSTREAM.toml`)
- **License:** MIT (see `LICENSE`)
- **Guarantees:** zero OS syscalls, zero global mutable state, caller-owned
  `SegAlloc` memory, 0-byte import, portable across all 6 ABIs and Ruby EXE1.
- **Upstream independence:** `~/Sharkk/unown` remains completely independent
  and buildable on its own (`make` in upstream Unown).

## Updating the Snapshot

```bash
bash tools/sync_unown_snapshot.sh --from /path/to/unown
bash tools/sync_unown_snapshot.sh --check
```

The snapshot normalizes imports to canonical workspace sources. `--check` verifies the source hashes and the separately pinned flattened EXE1 region, not equivalence between them. Review that region and update `embedded_sha256` in `UPSTREAM.toml` when refreshing the embedded solver.

Update `UPSTREAM.toml` with the new commit hash and `UNOWN_EMBEDDED_REV` in
`src/compiler/verify/unown_solver.asm`, then run the full bootstrap and
verification gates.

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
