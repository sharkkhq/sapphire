// tools/kdb/trace/io.asm — Layer 0: Platform-independent I/O vtable for KTR/KIDX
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
    read_at:      u64
    write_append: u64
    sync:         u64
    size:         u64
    truncate:     u64
end
assert KtrIoVtable.SIZE == 40
assert KtrIoVtable.read_at == 0
assert KtrIoVtable.write_append == 8
assert KtrIoVtable.sync == 16
assert KtrIoVtable.size == 24
assert KtrIoVtable.truncate == 32
