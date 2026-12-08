// std/os/thread.asm — Layer 2: Unified Cross-OS Zero-Byte Threading Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> std/os/thread_linux.asm
//   - macOS  (`darwin_a64`)             -> std/os/thread_darwin.asm
//   - Win64  (`win64_x64`, `win64_a64`) -> std/os/win32_proc.asm (thread_create / thread_join)
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS Aliases (all 5 targets):
//   spawn, join

if_abi linux
    import "thread_linux.asm" as impl

    alias spawn            = impl.spawn
    alias join             = impl.join
    alias exit             = impl.exit
    alias self             = impl.self
    alias cond_init        = impl.cond_init
    alias cond_wait        = impl.cond_wait
    alias cond_signal      = impl.cond_signal
    alias cond_broadcast   = impl.cond_broadcast
    alias barrier_init     = impl.barrier_init
    alias barrier_wait     = impl.barrier_wait
    alias rwlock_init      = impl.rwlock_init
    alias rwlock_rlock     = impl.rwlock_rlock
    alias rwlock_try_rlock = impl.rwlock_try_rlock
    alias rwlock_runlock   = impl.rwlock_runlock
    alias rwlock_wlock     = impl.rwlock_wlock
    alias rwlock_try_wlock = impl.rwlock_try_wlock
    alias rwlock_wunlock   = impl.rwlock_wunlock

    region text, align=16
        emit impl.text
    end
elseif_abi darwin
    import "thread_darwin.asm" as impl

    alias spawn          = impl.spawn
    alias join           = impl.join
    alias cond_init      = impl.cond_init
    alias cond_wait      = impl.cond_wait
    alias cond_signal    = impl.cond_signal
    alias cond_broadcast = impl.cond_broadcast
    alias barrier_init   = impl.barrier_init
    alias barrier_wait   = impl.barrier_wait

    region text, align=16
        emit impl.text
    end
elseif_abi win64
    import "win32_proc.asm" as impl

    alias spawn        = impl.thread_create
    alias join         = impl.thread_join
    alias thread_close = impl.thread_close
    alias thread_id    = impl.thread_id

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
