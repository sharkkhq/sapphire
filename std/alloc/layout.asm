// Layer 0: caller-owned contiguous storage. Capacities count elements, not bytes.
module_version 1, 0, 0

struct VmBuffer, layout=c
	data: ptr
	len: usize
	capacity: usize
	mapped_bytes: usize
	element_bytes: usize
end
assert VmBuffer.SIZE == 40
assert VmBuffer.ALIGN == 8
