// The command stream uses fd numbers even on Windows, where file routines
// otherwise expect native handles. Both aliases have the same short-I/O ABI.
module_version 1, 0, 0
if_abi win64
	import "std/os/io.asm" as impl
else
	import "std/os/fs.asm" as impl
end

// hydro: function read(fd: i64, dst: *u8, len: usize): isize
alias read = impl.read
// hydro: function write(fd: i64, src: *const u8, len: usize): isize
alias write = impl.write
