# Local Packages & Package Entry Points

Sapphire reuses `sapphire.toml` `[packages]` mappings as a **resolution-only**
mechanism for local packages. There is no fetching, registry, network access,
or version solving.

## Root manifest

A project manifest maps direct dependency names to directories relative to the
manifest that declares them:

```toml
[packages]
liba = "libs/a"
libb = "libs/b"
```

Explicit subpath imports keep working exactly as before:

```asm
import "liba/unit.asm" as unit
```

## Package manifests and `[package]`

A package directory may contain its own `sapphire.toml`. The `[package]`
section names the public entry file relative to that package directory:

```toml
[package]
sapphire = "lib.asm"
# Hydro entry (accepted by the Sapphire manifest parser for shared manifests)
hydro = "lib.hydro"
```

A bare import selects the declared entry:

```asm
import "liba" as a          // resolves libs/a/<sapphire entry>
import "liba/extra.asm" as e // explicit subpath still works
```

An entry path must remain inside its package directory (`..` escapes are
rejected). If a mapped package has no `[package] sapphire` entry, or the entry
file is missing, a bare import fails with a diagnostic naming the import site,
the package, and the package manifest path. Explicit subpath imports remain
valid even when no entry is declared.

## Transitive dependencies and scoping

Each package manifest may declare its own `[packages]` table. Paths are resolved
relative to the **declaring manifest**, not the top-level invocation directory:

```toml
# libs/a/sapphire.toml
[package]
sapphire = "lib.asm"
[packages]
shared = "../shared"
util = "../a-util"
```

Resolution for an import inside a package module walks that package's manifest
chain (its own `[packages]`, then declaring parents up to the root manifest).
Package-local aliases therefore do not leak into the host or siblings. Two
packages that map the same directory (including canonically equivalent paths)
resolve to the **same module**, so symbols and types have one identity.

Manifest loading is eager enough to detect dependency cycles deterministically.
Diagnostics include manifest paths and the dependency chain, e.g.:

```text
cyc1/sapphire.toml:1: error: package manifest dependency cycle: sapphire.toml -> cyc1/sapphire.toml -> cyc2/sapphire.toml -> cyc1/sapphire.toml
```

Duplicate package names within the same manifest scope are rejected with the
manifest path and line.

## Resolution order and interaction with other path forms

For `import` / `include` paths:

1. **Explicit absolute paths** are probed directly.
2. **`std/...`** resolves against `--std` or the auto-discovered standard
   library directory.
3. **`<pkg>/...` and bare `<pkg>`** resolve through the scoped `[packages]`
   tables described above; bare imports select the package's Sapphire entry.
4. **Other relative paths** search the importing file's directory, then each
   `-I <dir>` in order, then the discovered project root, with target-specific
   variants probed before the plain filename.

`-I` directories are searched only for ordinary relative paths and never
redefine package mappings. Moving a package entry file requires editing only
the owning package's manifest.

## Working directory independence

Project discovery walks upward from the current working directory, so builds
from a project root and from a nested working directory resolve the same
packages and entries. Pass explicit relative source paths as needed from nested
directories; package identity is canonical-path based.
