pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp2_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
// Differential lexer token-field dumper: lex_dump(file, src, slen) -> ntoks
// Copies (kind, line, lo, hi) per token into state ST_OUT_BUF buffer (32 bytes/token).
contract lex_dump
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1600
	stack_net 0
end
lex_dump:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let toks @ abi.s0, ntoks @ abi.s1, dst @ abi.s2, i @ abi.s3, out @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// The dump destination is not a compiler output buffer. Keep compact
			// diagnostics from recording full-State error metadata while lexing.
			out = mem64[state + sapphire.ST_OUT_BUF]
			t0 = 0
			mem64[state + sapphire.ST_OUT_BUF] = t0
			invoke lexer.lex_source
			mem64[state + sapphire.ST_OUT_BUF] = out
			toks = r0
			ntoks = r1
			i = 0
			dst = out
			while i <u ntoks do
				t0 = mem64[toks]
				mem64[dst] = t0
				t0 = mem64[toks + 8]
				mem64[dst + 8] = t0
				t0 = mem64[toks + 24]
				mem64[dst + 16] = t0
				t0 = mem64[toks + 32]
				mem64[dst + 24] = t0
				toks += 40
				dst += 32
				i += 1
			end
			r0 = ntoks
		end
		ret
	end
