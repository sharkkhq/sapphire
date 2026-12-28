import "std/host_exe.asm" as host
org host.ORG_BASE
pin state @ sysv_x64:r15, aapcs64:x28
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
include once "src/state_aliases.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
emit ieee.text

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r @ abi.ret0
		let idx @ abi.s0, ptr @ abi.s1, old @ abi.s2, count @ abi.s3, saved @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stage: u64, benchmark: u64), align 16
			mem64[stack + frame.benchmark] = a0
			if_arch x86
				lea r15, [rel state_data]
			elseif_arch aarch64
				adr x28, state_data
			end
			movi @a0, 1048576
			invoke sys.mmap_anon
			mem64[state + sapphire.ST_ARENA_CUR] = r
			a0 = r
			movi @a1, 1048576
			a0 += a1
			mem64[state + sapphire.ST_ARENA_END] = a0
			a0 = mem64[stack + frame.benchmark]
			if a0 >u 1 then
				goto .bench
			end
			addr.near @ptr, keywords
			addr.near @saved, saved_data
			a0 = 2
			mem64[stack + frame.stage] = a0
			idx = 0
			while idx <u 16 do
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._lex_keyword_slot
				if a0 ~= ptr then
					goto .fail
				end
				a0 = mem8[ptr + 8]
				if a1 ~= a0 then
					goto .fail
				end
				a0 = mem8[ptr + 9]
				if a2 ~= a0 then
					goto .fail
				end
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._intern_ident
				old = r
				mem64[saved + idx * 8] = old
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._intern_ident
				if r ~= old then
					goto .fail
				end
				ptr += 16
				idx += 1
			end
			// A separate state/arena resets the cache.
			a0 = 3
			mem64[stack + frame.stage] = a0
			movi @a0, 1048576
			invoke sys.mmap_anon
			mem64[state + sapphire.ST_ARENA_CUR] = r
			a0 = r
			movi @a1, 1048576
			a0 += a1
			mem64[state + sapphire.ST_ARENA_END] = a0
			a0 = 0
			mem64[state + sapphire.ST_INTERN_TBL] = a0
			addr.near @a0, keywords
			a1 = 3
			invoke lexer._intern_ident
			if r == 0 then
				goto .fail
			end
			addr.near @a0, keywords
			a0 += 16
			a1 = 2
			invoke lexer._intern_ident
			if r == 0 then
				goto .fail
			end
			a0 = 4
			mem64[stack + frame.stage] = a0
			idx = 0
			addr.near @ptr, keywords
			while idx <u 16 do
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._intern_ident
				mem64[saved + idx * 8] = r
				ptr += 16
				idx += 1
			end
			// Growth must preserve all keyword pointers and their cache entries.
			a0 = 5
			mem64[stack + frame.stage] = a0
			count = 0
			addr.near @ptr, dynamic
			while count <u 4095 do
				a0 = ptr
				a1 = 8
				movi @a2, 0x4141414141414141
				mem64[ptr] = a2
				a2 = count
				a2 &= 15
				a2 += 'A'
				mem8[ptr + 4] = a2
				a2 = count
				a2 >>= 4
				a2 &= 15
				a2 += 'A'
				mem8[ptr + 5] = a2
				a2 = count
				a2 >>= 8
				a2 &= 15
				a2 += 'A'
				mem8[ptr + 6] = a2
				a2 = count
				a2 >>= 12
				a2 += 'A'
				mem8[ptr + 7] = a2
				invoke lexer._intern_ident
				count += 1
			end
			a0 = 6
			mem64[stack + frame.stage] = a0
			idx = 0
			addr.near @ptr, keywords
			while idx <u 16 do
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._intern_ident
				old = mem64[saved + idx * 8]
				if r ~= old then
					goto .fail
				end
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._intern_ident
				if r ~= old then
					goto .fail
				end
				ptr += 16
				idx += 1
			end
			// Non-keyword prefixes and case variants must never return a keyword pointer.
			a0 = 7
			mem64[stack + frame.stage] = a0
			addr.near @a0, keywords
			a1 = 3
			invoke lexer._intern_ident
			old = r
			addr.near @a0, near_keyword
			a1 = 3
			invoke lexer._intern_ident
			if r == old then
				goto .fail
			end
			addr.near @a0, keywords
			a0 += 16
			a1 = 2
			invoke lexer._intern_ident
			old = r
			addr.near @a0, near_keyword
			a0 += 8
			a1 = 2
			invoke lexer._intern_ident
			if r == old then
				goto .fail
			end
			addr.near @ptr, near_words
			idx = 0
			while idx <u 6 do
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._lex_keyword_slot
				if a2 ~= 0 then
					goto .fail
				end
				ptr += 16
				idx += 1
			end
			// Token text is canonical in mmap mode; arena mode still emits the same kinds.
			a0 = 8
			mem64[stack + frame.stage] = a0
			addr.near @a0, filename
			addr.near @a1, source
			a2 = 7
			invoke lexer.lex_source_mmap
			ptr = r
			if a3 == 0 then
				goto .fail
			end
			old = mem64[ptr + sapphire.TK_TEXT]
			if old == 0 then
				goto .fail
			end
			ptr += sapphire.TK_SIZE
			a0 = mem64[ptr + sapphire.TK_TEXT]
			if a0 ~= old then
				goto .fail
			end
			addr.near @a0, filename
			addr.near @a1, source
			a2 = 7
			invoke lexer.lex_source
			ptr = r
			a0 = mem64[ptr + sapphire.TK_KIND]
			if a0 ~= sapphire.TOK_IDENT then
				goto .fail
			end
			ptr += sapphire.TK_SIZE
			a0 = mem64[ptr + sapphire.TK_KIND]
			if a0 ~= sapphire.TOK_IDENT then
				goto .fail
			end
			r = 0
			goto .done
			.bench:
			addr.near @ptr, keywords
			if a0 >u 2 then
				addr.near @ptr, generic_words
			end
			idx = 0
			count = 0
			movi @saved, 2000000
			while count <u saved do
				a0 = ptr
				a1 = mem8[ptr + 8]
				invoke lexer._intern_ident
				ptr += 16
				idx += 1
				if idx == 5 then
					addr.near @ptr, keywords
					a0 = mem64[stack + frame.benchmark]
					if a0 >u 2 then
						addr.near @ptr, generic_words
					end
					idx = 0
				end
				count += 1
			end
			r = 0
			goto .done
			.fail:
			r = mem64[stack + frame.stage]
			.done:
		end
		ret
	end

filename: byte "t.asm", 0
source: byte "end end", 0
near_keyword: byte "enx", 0, 0, 0, 0, 0, "IF", 0, 0, 0, 0, 0, 0
keywords:
	byte "end", 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0
	byte "if", 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
	byte "then", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "frame", 0, 0, 0, 5, 1, 0, 0, 0, 0, 0, 0
	byte "invoke", 0, 0, 6, 2, 0, 0, 0, 0, 0, 0
	byte "do", 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
	byte "let", 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0
	byte "ret", 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0
	byte "goto", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "else", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "byte", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "align", 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0
	byte "match", 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0
	byte "when", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "while", 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0
	byte "return", 0, 0, 6, 0, 0, 0, 0, 0, 0, 0
near_words:
	byte "enx", 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0
	byte "IF", 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
	byte "theN", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "framE", 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0
	byte "invokE", 0, 0, 6, 0, 0, 0, 0, 0, 0, 0
	byte "endx", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
generic_words:
	byte "xy", 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
	byte "foo", 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0
	byte "word", 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0
	byte "symbol", 0, 0, 6, 0, 0, 0, 0, 0, 0, 0
	byte "generic", 0, 7, 0, 0, 0, 0, 0, 0, 0
align 4096
text_end:
align 8
dynamic: fill 16, 0
saved_data: fill 128, 0
state_data: fill sapphire.ST_SIZE, 0
mem_end = text_end + 0x2000
