# Bootstrap Sapphire from a seed

Building the compiler? Start with the checked-in executable for your host. You need Make, standard shell utilities and `sha256sum` or `shasum`, not a C compiler or a downloaded toolchain. From the repository root:

```sh
make
./sapphire version
```

On a clean build, the [Makefile](../Makefile) checks the selected Stage-0 seed against [SHA256SUMS](SHA256SUMS) before staging it as `bootstrap/sapphire`.

| Host | Stage-0 seed |
| --- | --- |
| Linux x86-64 | `sapphire-sysv_x64` |
| Linux AArch64 | `sapphire-aapcs64` |
| macOS Apple Silicon | `sapphire-darwin_a64` (ad-hoc signed) |

Stage-0 builds [the compiler](../src/sapphire.asm) as Stage-1. Stage-1 builds the same source as Stage-2. Only a byte-for-byte match with `cmp` promotes Stage-2 to `./sapphire`. This checks reproducibility, not the identity of the seed publisher.

## When changing the language

Implement and test new syntax using the existing seeds **before** adopting it in the compiler itself. For an intentional seed promotion, run `make update-bootstrap`. Review [the promotion script](../tools/update_bootstrap.sh), all three cross-built seeds and their refreshed checksums together. Ordinary compiler refactors do not require promotion.
