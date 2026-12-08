// tools/defogger/trace/io.asm — Layer 0: Platform-independent I/O vtable for KTR/KIDX
// Emits 0 bytes on import. Core trace/ modules perform NO OS syscalls; all storage
// access goes through this caller-supplied function table.
// Dependencies: none (genuinely freestanding)

// SysV x86-64 callback signatures:
//   read_at(rdi=ctx, rsi=offset, rdx=buf, rcx=len) -> rax=bytes_read (>=0) or -errno (<0)
//   write_append(rdi=ctx, rsi=buf, rdx=len)        -> rax=bytes_written (>=0) or -errno (<0)
//   sync(rdi=ctx)                                  -> rax=0 or -errno (<0)
//   size(rdi=ctx)                                  -> rax=file_size (>=0) or -errno (<0)
//   truncate(rdi=ctx, rsi=new_size)                -> rax=0 or -errno (<0)

struct KtrIoVtable
    read_at:      u64  // advise:callback read_at
    write_append: u64  // advise:callback write_append
    sync:         u64  // advise:callback sync
    size:         u64  // advise:callback size
    truncate:     u64  // advise:callback truncate
end
assert KtrIoVtable.SIZE == 40
assert KtrIoVtable.read_at == 0
assert KtrIoVtable.write_append == 8
assert KtrIoVtable.sync == 16
assert KtrIoVtable.size == 24
assert KtrIoVtable.truncate == 32

if_arch x86_64
    contract read_at
        callback
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 64
        stack_net 0
    end
    contract write_append
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 64
        stack_net 0
    end
    contract sync
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract size
        callback
        inputs    rdi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 16
        stack_net 0
    end
    contract truncate
        callback
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
        stack_max 16
        stack_net 0
    end
end
