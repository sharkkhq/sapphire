// std/types.asm — Layer 0: Freestanding foundational data layouts (0 bytes emitted)
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// Contiguous byte slice (non-owning)
struct Span
	ptr: u64
	len: u64
end
assert Span.SIZE == 16

// Growable or fixed-capacity byte buffer header (caller-owned storage)
struct Buf
	ptr: u64
	len: u64
	cap: u64
end
assert Buf.SIZE == 24

// Linear bump arena header (caller-owned backing memory)
struct Arena
	cur:  u64
	endp: u64
	base: u64
end
assert Arena.SIZE == 24
