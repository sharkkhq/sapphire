// std/os/proc.asm — Layer 2: Unified Cross-OS Zero-Byte Process Façade
// Targets: `sysv_x64`, `aapcs64`, `darwin_a64`, `win64_x64`, `win64_a64`.
// Dispatches via zero-byte `alias` to:
//   - Linux  (`sysv_x64`, `aapcs64`)    -> std/os/linux_proc.asm
//   - macOS  (`darwin_a64`)             -> std/os/darwin_proc.asm
//   - Win64  (`win64_x64`, `win64_a64`) -> std/os/win32_proc.asm
// Emits 0 bytes on import. Caller emits `text` (and `iat`/`idt`/`rdata` on win64).
//
// Common Cross-OS Aliases:
//   find_on_path (all 5 targets), pipe_create (darwin, win64)
// Plus OS-native process/descriptor exports forwarded directly without thunks.

if_abi linux
    import "linux_proc.asm" as impl

    alias find_on_path    = impl.proc_find_on_path
    alias fork_proc       = impl.fork_proc
    alias execve          = impl.execve
    alias wait4           = impl.wait4
    alias kill_proc       = impl.kill_proc
    alias getppid         = impl.getppid
    alias dup2            = impl.dup2
    alias dup3            = impl.dup3
    alias fcntl           = impl.fcntl
    alias setsid          = impl.setsid
    alias spawn_capture   = impl.spawn_capture
    alias rt_sigaction    = impl.rt_sigaction
    alias rt_sigprocmask  = impl.rt_sigprocmask
    alias eventfd2        = impl.eventfd2
    alias signalfd4       = impl.signalfd4
    alias timerfd_create  = impl.timerfd_create
    alias timerfd_settime = impl.timerfd_settime

    region text, align=16
        emit impl.text
    end
elseif_abi darwin
    import "darwin_proc.asm" as impl

    alias find_on_path = impl.proc_find_on_path
    alias pipe_create  = impl.pipe_create
    alias fork_proc    = impl.fork_proc
    alias execve       = impl.execve
    alias wait4        = impl.wait4
    alias kill_proc    = impl.kill_proc
    alias getppid      = impl.getppid
    alias dup2         = impl.dup2
    alias fcntl        = impl.fcntl

    region text, align=16
        emit impl.text
    end
elseif_abi win64
    import "win32_proc.asm" as impl

    alias find_on_path     = impl.find_on_path
    alias pipe_create      = impl.pipe_create
    alias pipe_set_inherit = impl.pipe_set_inherit
    alias spawn            = impl.spawn
    alias spawn_stdio      = impl.spawn_stdio
    alias wait             = impl.wait
    alias wait_multiple    = impl.wait_multiple
    alias exit_code        = impl.exit_code
    alias terminate        = impl.terminate
    alias close            = impl.close
    alias env_get          = impl.env_get
    alias env_set          = impl.env_set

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
