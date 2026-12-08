// std/os/sync.asm — Layer 2: Unified Cross-OS Zero-Byte Synchronization Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> std/os/sync_linux.asm
//   - macOS  (`darwin_a64`)             -> std/os/sync_darwin.asm
//   - Win64  (`win64_x64`, `win64_a64`) -> std/os/sync_win32.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata`, plus
// optional `futex_text` on win64).
//
// Common Cross-OS Aliases (all 5 targets):
//   mutex_init, mutex_lock, mutex_trylock, mutex_unlock,
//   sem_wait, sem_post, once_init

if_abi linux
    import "sync_linux.asm" as impl

    alias mutex_init    = impl.mutex_init
    alias mutex_lock    = impl.mutex_lock
    alias mutex_trylock = impl.mutex_trylock
    alias mutex_unlock  = impl.mutex_unlock
    alias sem_init      = impl.sem_init
    alias sem_wait      = impl.sem_wait
    alias sem_trywait   = impl.sem_trywait
    alias sem_post      = impl.sem_post
    alias once_init     = impl.once_init
    alias once_begin    = impl.once_begin
    alias once_finish   = impl.once_finish
    alias futex_wait    = impl.futex_wait
    alias futex_wake    = impl.futex_wake

    region text, align=16
        emit impl.text
    end
elseif_abi darwin
    import "sync_darwin.asm" as impl

    alias mutex_init    = impl.mutex_init
    alias mutex_lock    = impl.mutex_lock
    alias mutex_trylock = impl.mutex_trylock
    alias mutex_unlock  = impl.mutex_unlock
    alias sem_init      = impl.sem_init
    alias sem_wait      = impl.sem_wait
    alias sem_post      = impl.sem_post
    alias once_init     = impl.once_init
    alias futex_wait    = impl.futex_wait
    alias futex_wake    = impl.futex_wake

    region text, align=16
        emit impl.text
    end
elseif_abi win64
    import "sync_win32.asm" as impl

    alias mutex_init           = impl.mutex_init
    alias mutex_lock           = impl.mutex_lock
    alias mutex_trylock        = impl.mutex_trylock
    alias mutex_unlock         = impl.mutex_unlock
    alias sem_create           = impl.sem_create
    alias sem_wait             = impl.sem_wait
    alias sem_post             = impl.sem_post
    alias once_init            = impl.once_init
    alias once_begin           = impl.once_begin
    alias once_finish          = impl.once_finish
    alias cond_init            = impl.cond_init
    alias cond_wait            = impl.cond_wait
    alias cond_wake_one        = impl.cond_wake_one
    alias cond_wake_all        = impl.cond_wake_all
    alias rwlock_lock_shared   = impl.rwlock_lock_shared
    alias rwlock_unlock_shared = impl.rwlock_unlock_shared
    alias event_create         = impl.event_create
    alias event_set            = impl.event_set
    alias event_reset          = impl.event_reset
    alias event_wait           = impl.event_wait
    alias handle_close         = impl.handle_close
    alias wait_on_address      = impl.wait_on_address
    alias wake_address_one     = impl.wake_address_one
    alias wake_address_all     = impl.wake_address_all

    region text, align=16
        emit impl.text
    end

    region futex_text, align=16
        emit impl.futex_text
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
