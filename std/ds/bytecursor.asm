// Layer 1: bounds-checked little-endian decoding. No allocation or OS dependencies.
// Slices borrow the caller's span and remain valid until that storage is changed or freed.
module_version 1, 0, 0

OK = 0
ERR_INVALID = -1
ERR_TRUNCATED = -2
ERR_OVERFLOW = -3

struct ByteCursor, layout=c
	data: u64
	len: u64
	pos: u64
end
assert ByteCursor.SIZE == 24
struct Slice, layout=c
	data: u64
	len: u64
end
assert Slice.SIZE == 16

// hydro: function init(cursor: *ByteCursor, data: *const u8, len: usize): i64
contract init
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end
// hydro: function add(a: usize, b: usize, out: *usize): i64
contract add
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end
// hydro: function mul(a: usize, b: usize, out: *usize): i64
contract mul
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
// hydro: function remaining(cursor: *const ByteCursor): usize
contract remaining
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_max 0
	stack_net 0
end
// hydro: function position(cursor: *const ByteCursor): usize
contract position
	inputs abi.arg0
	outputs abi.ret0
	clobbers flags
	stack_max 0
	stack_net 0
end
// hydro: function slice(cursor: *ByteCursor, len: usize, out: *Slice): i64
contract slice
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.t0, abi.t1, abi.arg0, abi.arg1, flags
	stack_max 0
	stack_net 0
end
// hydro: function read_u8(cursor: *ByteCursor, out: *u8): i64
contract read_u8
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.t0, abi.t1, abi.arg0, abi.arg1, abi.arg2, abi.lr, flags
	stack_max 64
	stack_net 0
end
// hydro: function read_u16(cursor: *ByteCursor, out: *u16): i64
contract read_u16
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.t0, abi.t1, abi.arg0, abi.arg1, abi.arg2, abi.lr, flags
	stack_max 64
	stack_net 0
end
// hydro: function read_u32(cursor: *ByteCursor, out: *u32): i64
contract read_u32
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.t0, abi.t1, abi.arg0, abi.arg1, abi.arg2, abi.lr, flags
	stack_max 64
	stack_net 0
end
// hydro: function read_u64(cursor: *ByteCursor, out: *u64): i64
contract read_u64
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.t0, abi.t1, abi.arg0, abi.arg1, abi.arg2, abi.lr, flags
	stack_max 64
	stack_net 0
end
contract _read
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

alias checked_add = add
alias checked_mul = mul
alias read_u16_le = read_u16
alias read_u32_le = read_u32
alias read_u64_le = read_u64
alias read_slice = slice

region text, align=16
init:
	do
		let cursor @ abi.arg0, data @ abi.arg1, length @ abi.arg2, result @ abi.ret0, value @ abi.t0
		if cursor == 0 then
			result = ERR_INVALID
			ret
		end
		if data == 0 then
			if length ~= 0 then
				result = ERR_INVALID
				ret
			end
		end
		value := data
		value += length
		if value <u data then
			result = ERR_OVERFLOW
			ret
		end
		mem64[cursor + ByteCursor.data] = data
		mem64[cursor + ByteCursor.len] = length
		value = 0
		mem64[cursor + ByteCursor.pos] = value
		result = OK
		ret
	end
add:
	do
		let a @ abi.arg0, b @ abi.arg1, out @ abi.arg2, value @ abi.t0, result @ abi.ret0
		if out == 0 then
			result = ERR_INVALID
			ret
		end
		value := a
		value += b
		if value <u a then
			result = ERR_OVERFLOW
			ret
		end
		mem64[out] = value
		result = OK
		ret
	end
mul:
	do
		let a @ abi.arg0, b @ abi.arg1, out @ abi.arg2, value @ abi.t0, limit @ abi.t1, result @ abi.ret0
		if out == 0 then
			result = ERR_INVALID
			ret
		end
		if b == 0 then
			mem64[out] = b
			result = OK
			ret
		end
		if a == 0 then
			mem64[out] = a
			result = OK
			ret
		end
		limit := a
		value = 0
		while b ~= 0 do
			a := b
			a &= 1
			if a ~= 0 then
				value += limit
				if value <u limit then
					result = ERR_OVERFLOW
					ret
				end
			end
			b >>= 1
			if b ~= 0 then
				a = -1
				a >>= 1
				if limit >u a then
					result = ERR_OVERFLOW
					ret
				end
				limit <<= 1
			end
		end
		mem64[out] = value
		result = OK
		ret
	end
remaining:
	do
		let cursor @ abi.arg0, value @ abi.t0, result @ abi.ret0
		if cursor == 0 then
			result = 0
			ret
		end
		value = mem64[cursor + ByteCursor.pos]
		result = mem64[cursor + ByteCursor.len]
		if value >u result then
			result = 0
			ret
		end
		result -= value
		ret
	end
position:
	do
		let cursor @ abi.arg0, result @ abi.ret0
		if cursor == 0 then
			result = 0
			ret
		end
		result = mem64[cursor + ByteCursor.pos]
		ret
	end
// _read(cursor, length, out) -> pointer to checked bytes, or 0; ret0 status.
// On success it advances; on failure it writes neither cursor nor output.
_read:
	do
		let cursor @ abi.arg0, length @ abi.arg1, out @ abi.arg2, pos @ abi.t0, endpos @ abi.t1, result @ abi.ret0
		if cursor == 0 then
			result = ERR_INVALID
			ret
		end
		if out == 0 then
			result = ERR_INVALID
			ret
		end
		pos = mem64[cursor + ByteCursor.pos]
		endpos = mem64[cursor + ByteCursor.len]
		if pos >u endpos then
			result = ERR_INVALID
			ret
		end
		endpos -= pos
		if length >u endpos then
			result = ERR_TRUNCATED
			ret
		end
		endpos := pos
		endpos += length
		if endpos <u pos then
			result = ERR_OVERFLOW
			ret
		end
		mem64[cursor + ByteCursor.pos] = endpos
		result = mem64[cursor + ByteCursor.data]
		result += pos
		ret
	end
slice:
	do
		let cursor @ abi.arg0, length @ abi.arg1, out @ abi.arg2, pos @ abi.t0, endpos @ abi.t1, result @ abi.ret0
		if cursor == 0 then
			result = ERR_INVALID
			ret
		end
		if out == 0 then
			result = ERR_INVALID
			ret
		end
		pos = mem64[cursor + ByteCursor.pos]
		endpos = mem64[cursor + ByteCursor.len]
		if pos >u endpos then
			result = ERR_INVALID
			ret
		end
		endpos -= pos
		if length >u endpos then
			result = ERR_TRUNCATED
			ret
		end
		endpos := pos
		endpos += length
		if endpos <u pos then
			result = ERR_OVERFLOW
			ret
		end
		mem64[cursor + ByteCursor.pos] = endpos
		result = mem64[cursor + ByteCursor.data]
		result += pos
		mem64[out + Slice.data] = result
		mem64[out + Slice.len] = length
		result = OK
		ret
	end
read_u8:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, result @ abi.ret0
		a2 := a1
		a1 = 1
		frame save abi.lr, align 16
			invoke _read
		end
		if result <s 0 then
			ret
		end
		t0 = mem8[result]
		mem8[a2] = t0
		result = OK
		ret
	end
read_u16:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, result @ abi.ret0
		a2 := a1
		a1 = 2
		frame save abi.lr, align 16
			invoke _read
		end
		if result <s 0 then
			ret
		end
		t0 = mem8[result]
		t1 = mem8[result + 1]
		t1 <<= 8
		t0 |= t1
		mem16[a2] = t0
		result = OK
		ret
	end
read_u32:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, result @ abi.ret0
		a2 := a1
		a1 = 4
		frame save abi.lr, align 16
			invoke _read
		end
		if result <s 0 then
			ret
		end
		t0 = mem8[result]
		t1 = mem8[result + 1]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[result + 2]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[result + 3]
		t1 <<= 24
		t0 |= t1
		mem32[a2] = t0
		result = OK
		ret
	end
read_u64:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1, result @ abi.ret0
		a2 := a1
		a1 = 8
		frame save abi.lr, align 16
			invoke _read
		end
		if result <s 0 then
			ret
		end
		t0 = mem8[result]
		t1 = mem8[result + 1]
		t1 <<= 8
		t0 |= t1
		t1 = mem8[result + 2]
		t1 <<= 16
		t0 |= t1
		t1 = mem8[result + 3]
		t1 <<= 24
		t0 |= t1
		t1 = mem8[result + 4]
		t1 <<= 32
		t0 |= t1
		t1 = mem8[result + 5]
		t1 <<= 40
		t0 |= t1
		t1 = mem8[result + 6]
		t1 <<= 48
		t0 |= t1
		t1 = mem8[result + 7]
		t1 <<= 56
		t0 |= t1
		mem64[a2] = t0
		result = OK
		ret
	end
end
