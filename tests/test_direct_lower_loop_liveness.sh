#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
SAP="${SAPPHIRE:-./sapphire}"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/direct_loop.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/loops.hydro" <<'EOF'
module_version 1, 0, 0
region text
export function nested(nbytes: u64, width: u64, salt: u64): u64
	local rows = nbytes >> 3
	local total: u64 = 0
	local i: u64 = 0
	while i < rows do
		local bias = i + salt
		local j: u64 = 0
		while j < width do
			j = j + 1
			if j == 2 then
				continue
			elseif j == 5 then
				break
			else
				local term = j + bias
				total = total + term
			end
		end
		i = i + 1
	end
	return total
end
end
EOF

# Use the difftest compiler environment for the assembly parser and output sink.
python3 tests/difftest/gen_env.py --root "$PWD" --out-dir "$TMP/env" tests/difftest/fixtures/wp18a_sapphire_env.asm
cp tests/difftest/fixtures/wp18a_sys_stub.asm "$TMP/output.asm"
cat >> "$TMP/output.asm" <<'EOF'
out_bytes:
	do
		let source @ abi.arg0, count @ abi.arg1, dest @ abi.arg2, length @ abi.arg3, tmp @ abi.t0
		dest = mem64[state + sapphire.ST_OUT_BUF]
		length = mem64[state + sapphire.ST_OUT_LEN]
		while count ~= 0 do
			tmp = mem8[source]
			mem8[dest + length] = tmp
			source += 1
			length += 1
			count -= 1
		end
		mem64[state + sapphire.ST_OUT_LEN] = length
		ret
	end
EOF
cat > "$TMP/driver.asm" <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28
import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
import "loops.hydro" as loops
import "src/ieee.hydro" as direct
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit mem.text
emit loops.text
emit direct.text
include once "output.asm" as sys
include once "src/ieee.asm" as ieee
include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0
		let left @ abi.s0, right @ abi.s1, index @ abi.s2, expected @ abi.s3, status @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(actual: u64[32], oracle: u64[32], output: u8[sapphire.ST_SIZE]), align 16
			addr_stack @state, frame.output
			addr_stack @left, frame.actual
			addr_stack @right, frame.oracle
			status = 1
			a0 = 32
			a1 = 7
			a2 = 7
			invoke loops.nested
			if r0 ~= 134 then
				goto .failed
			end
			a0 = 7
			a1 = 7
			a2 = 7
			invoke loops.nested
			if r0 ~= 0 then
				goto .failed
			end
			status = 2
			index = 0
			while index <u 256 do
				tmp = index
				tmp = ~tmp
				mem64[left + index] = tmp
				mem64[right + index] = tmp
				index += 8
			end
			a0 = left
			a1 = 13
			a2 = 17
			a3 = 32
			invoke direct.bi_mul_add_n
			a0 = right
			a1 = 13
			a2 = 17
			a3 = 32
			invoke ieee.bi_mul_add_n
			.compare:
			a0 = left
			a1 = right
			a2 = 256
			invoke mem.cmp
			if r0 ~= 0 then
				goto .failed
			end
			if status == 2 then
				status = 3
				a0 = left
				a1 = 23
				invoke direct.bi_mul_pow10
				a0 = right
				a1 = 23
				invoke ieee.bi_mul_pow10
				goto .compare
			end
			index = 0
			while index <u 2 do
				status = 4
				addr.near @a0, decimal
				a1 = index
				invoke ieee.parse_float_bits
				expected = r0
				if r1 ~= 1 then
					goto .failed
				end
				addr.near @a0, decimal
				a1 = index
				invoke direct.parse_float_bits
				if r1 ~= 1 then
					goto .failed
				end
				if r0 ~= expected then
					goto .failed
				end
				status = 5
				a0 = -1
				a1 = index
				a2 = 1
				invoke ieee.u64_to_fp_bits
				expected = r0
				a0 = -1
				a1 = index
				a2 = 1
				invoke direct.u64_to_fp_bits
				if r0 ~= expected then
					goto .failed
				end
				index += 1
			end
			mem64[state + sapphire.ST_OUT_BUF] = right
			tmp = 256
			mem64[state + sapphire.ST_OUT_CAP] = tmp
			index = 0
			while index <u 256 do
				status = 6
				tmp = 0
				mem64[state + sapphire.ST_OUT_LEN] = tmp
				a0 = index
				invoke ieee.out_fp_imm8
				a0 = index
				a1 = left
				invoke direct.format_fp_imm8
				tmp = mem64[state + sapphire.ST_OUT_LEN]
				if r0 ~= tmp then
					goto .failed
				end
				a1 = 0
				mem8[right + r0] = a1
				a2 = r0
				a0 = left
				a1 = right
				invoke mem.cmp
				if r0 ~= 0 then
					goto .failed
				end
				status = 7
				a0 = right
				a1 = 0
				invoke ieee.parse_float_bits
				expected = r0
				a0 = expected
				invoke ieee.encode_fp_imm8
				if r0 ~= 1 then
					goto .failed
				end
				if r1 ~= index then
					goto .failed
				end
				a0 = expected
				invoke direct.encode_fp_imm8
				if r0 ~= 1 then
					goto .failed
				end
				if r1 ~= index then
					goto .failed
				end
				index += 1
			end
			status = 0
			.failed:
			r0 = status
		end
		ret
	end
decimal: byte "-123456789.125e-17", 0
text_end:
align host.PAGE_SIZE
data_start:
data_end:
emit host.footer
EOF

cases=(ok nested bi_mul_add_n bi_mul_pow10 parse_float_bits u64_to_fp_bits format_fp_imm8 encode_fp_imm8)
for abi in sysv_x64 aapcs64; do
	"$SAP" build --no-cache --no-legacy-hydro-text --target "$abi" -I "$TMP/env" -I "$PWD" "$TMP/driver.asm" -o "$TMP/$abi"
	chmod +x "$TMP/$abi"
	runner=()
	if [[ $abi == aapcs64 ]]; then runner=(qemu-aarch64); fi
	timeout 10 "${runner[@]}" "$TMP/$abi" || {
		result=$?
		echo "$abi: ${cases[$result]:-exit $result} failed" >&2
		exit 1
	}
	echo "$abi: nested loops and IEEE parity passed"
done
