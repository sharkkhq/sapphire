// Portable stat layout. Times are signed Unix seconds plus a nonnegative
// fractional nanosecond component. The first four fields match FileInfo.
module_version 1, 0, 0

struct FileMetadata, layout=c
	kind: u64
	size: u64
	device: u64
	inode: u64
	mode: u64
	nlink: u64
	uid: u64
	gid: u64
	atime: i64
	atime_ns: u64
	mtime: i64
	mtime_ns: u64
	ctime: i64
	ctime_ns: u64
end
assert FileMetadata.SIZE == 112
