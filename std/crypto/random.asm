// std/crypto/random.asm — Layer 2: Unified Cross-OS Zero-Byte CSPRNG Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> std/crypto/random_linux.asm
//   - macOS  (`darwin_a64`)             -> std/crypto/random_darwin.asm
//   - Win64  (`win64_x64`, `win64_a64`) -> std/crypto/random_win32.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Uniform Public API:
//   fill_bytes(dst: *u8, len: usize) -> isize (0 on success, negative on failure)
//   u64()                            -> (val: u64, ok: bool) in (rax, rdx) / (x0, x1)

if_abi linux
    import "random_linux.asm" as impl

    alias fill_bytes = impl.fill_bytes
    alias u64        = impl.u64

    region text, align=16
        emit impl.text
    end
elseif_abi darwin
    import "random_darwin.asm" as impl

    alias fill_bytes = impl.fill_bytes
    alias u64        = impl.u64

    region text, align=16
        emit impl.text
    end
elseif_abi win64
    import "random_win32.asm" as impl

    alias fill_bytes = impl.fill_bytes
    alias u64        = impl.u64

    region text, align=16
        emit impl.text
    end

    region iat, align=8
        emit impl.iat
    end

    region idt, align=4
        emit impl.idt
    end

    region rdata, align=8
        emit impl.rdata
    end
end
