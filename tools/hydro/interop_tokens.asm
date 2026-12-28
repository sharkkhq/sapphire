// The interface workspace owns the source and token slabs until the outer
// parse returns. Path, bindings and parser position stay with each importer.
struct Stream, layout=c
	next: ptr
	source: ptr
	length: u64
	tokens: ptr
	count: u64
end

BUCKETS = 256

contract acquire
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

// Called with the interface workspace pinned. Imports already live in this
// workspace; a new root snapshot must be copied before its caller unmaps it.
align 4
acquire:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let dest @ abi.s0, src @ abi.s1, length @ abi.s2, bucket @ abi.s3, entry @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			dest := a0
			t0 = mem64[state + defs.State.iface_disabled]
			if t0 ~= 0 then
				goto .fail
			end
			src = mem64[dest + defs.State.src_ptr]
			length = mem64[dest + defs.State.src_len]
			bucket = mem64[state + defs.State.iface_tokens]
			if bucket == 0 then
				a0 = BUCKETS * 8
				invoke hsys.alloc
				if r0 == 0 then
					goto .fail
				end
				bucket := r0
				mem64[state + defs.State.iface_tokens] = bucket
			end
			t0 := length
			t0 &= BUCKETS - 1
			t0 <<= 3
			bucket += t0
			entry = mem64[bucket]
			while entry ~= 0 do
				a0 := src
				a1 := length
				a2 = mem64[entry + Stream.source]
				a3 = mem64[entry + Stream.length]
				invoke hsys.streq_slice
				if r0 ~= 0 then
					goto .bind
				end
				entry = mem64[entry + Stream.next]
			end
			if dest ~= state then
				a0 := src
				a1 := length
				invoke interop_iface._iface_own
				if r0 == 0 then
					goto .fail
				end
				src := r0
				mem64[state + defs.State.src_ptr] = src
				mem64[state + defs.State.src_len] = length
				t0 = mem64[dest + defs.State.src_path]
				mem64[state + defs.State.src_path] = t0
			end
			invoke hlex.tokenize
			if r0 == 0 then
				goto .fail
			end
			a0 = Stream.SIZE
			invoke hsys.alloc
			if r0 == 0 then
				goto .fail
			end
			entry := r0
			t0 = mem64[bucket]
			mem64[entry + Stream.next] = t0
			mem64[entry + Stream.source] = src
			mem64[entry + Stream.length] = length
			t0 = mem64[state + defs.State.toks]
			mem64[entry + Stream.tokens] = t0
			t0 = mem64[state + defs.State.tok_cnt]
			mem64[entry + Stream.count] = t0
			mem64[bucket] = entry
			t0 = 0
			mem64[state + defs.State.tok_cap] = t0
		.bind:
			t0 = mem64[entry + Stream.source]
			mem64[dest + defs.State.src_ptr] = t0
			t0 = mem64[entry + Stream.tokens]
			mem64[dest + defs.State.toks] = t0
			t0 = mem64[entry + Stream.count]
			mem64[dest + defs.State.tok_cnt] = t0
			t1 = 0
			mem64[dest + defs.State.tok_cap] = t1
			r0 = 1
			goto .done
		.fail:
			t0 = 1
			mem64[state + defs.State.iface_disabled] = t0
			r0 = 0
		.done:
		end
		ret
	end
