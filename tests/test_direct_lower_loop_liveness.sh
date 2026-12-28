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
noinline function step(value: *u64): u64
	value.* += 10
	return 10
end
export function counted(): u64
	local total: u64 = 0
	for i in 0 ..< 3 do
		if step(&total) ~= 10 then return 0 end
	end
	return total
end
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

# Force the large-graph verifier path, then reuse its arrays for a tiny leaf.
{
	printf 'region stress\nexport function chain(seed: u64): u64\n\tlocal total = seed\n'
	for i in {1..80}; do
		printf '\tif total == %s then total += 1 end\n' "$i"
	done
	printf '\treturn total\nend\nexport function leaf(seed: u64): u64\n\treturn seed + 2\nend\nend\n'
} >> "$TMP/loops.hydro"

cat > "$TMP/driver.asm" <<'EOF'
import "std/host_exe.asm" as host
import "loops.hydro" as loops
import "src/ieee.hydro" as direct
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)
emit loops.text
emit loops.stress
emit direct.text

// Rolling 64-bit checksum over 32 u64 words: h = h * 31 ^ w
cksum32:
	do
		let a0 @ abi.arg0, ptr @ abi.arg2, r0 @ abi.ret0, i @ abi.t0, w @ abi.t1, mul31 @ abi.arg1
		ptr := a0
		r0 = 0
		i = 0
		mul31 = 31
		while i <u 256 do
			w = mem64[ptr + i]
			r0 *= mul31
			r0 ^= w
			i += 8
		end
		ret
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, tmp @ abi.t0
		let buf @ abi.s0, index @ abi.s1, expected @ abi.s2, status @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(actual: u64[32]), align 16
			addr_stack @buf, frame.actual
			status = 1
			invoke loops.counted
			if r0 ~= 30 then
				goto .failed
			end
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
			a0 = 1
			invoke loops.chain
			if r0 ~= 81 then
				goto .failed
			end
			a0 = 5
			invoke loops.leaf
			if r0 ~= 7 then
				goto .failed
			end
			status = 2
			index = 0
			while index <u 256 do
				tmp = index
				tmp = ~tmp
				mem64[buf + index] = tmp
				index += 8
			end
			a0 = buf
			a1 = 13
			a2 = 17
			a3 = 32
			invoke direct.bi_mul_add_n
			a0 = buf
			invoke cksum32
			movi @expected, 0xac4661fd5789120e
			if r0 ~= expected then
				goto .failed
			end
			status = 3
			a0 = buf
			a1 = 23
			invoke direct.bi_mul_pow10
			a0 = buf
			invoke cksum32
			movi @expected, 0x2154cf95358f320c
			if r0 ~= expected then
				goto .failed
			end
			status = 4
			addr.near @a0, decimal
			a1 = 0
			invoke direct.parse_float_bits
			if r1 ~= 1 then
				goto .failed
			end
			movi @expected, 0xbe1535afdfae083b
			if r0 ~= expected then
				goto .failed
			end
			addr.near @a0, decimal
			a1 = 1
			invoke direct.parse_float_bits
			if r1 ~= 1 then
				goto .failed
			end
			movi @expected, 0xb0a9ad7f
			if r0 ~= expected then
				goto .failed
			end
			status = 5
			a0 = -1
			a1 = 0
			a2 = 1
			invoke direct.u64_to_fp_bits
			movi @expected, 0xc3f0000000000000
			if r0 ~= expected then
				goto .failed
			end
			a0 = -1
			a1 = 1
			a2 = 1
			invoke direct.u64_to_fp_bits
			movi @expected, 0xdf800000
			if r0 ~= expected then
				goto .failed
			end
			index = 0
			while index <u 256 do
				status = 6
				a0 = index
				a1 = buf
				invoke direct.format_fp_imm8
				if r0 == 0 then
					goto .failed
				end
				if r0 >u 10 then
					goto .failed
				end
				tmp = 0
				mem8[buf + r0] = tmp
				status = 7
				a0 = buf
				a1 = 0
				invoke direct.parse_float_bits
				if r1 ~= 1 then
					goto .failed
				end
				a0 := r0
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
	"$SAP" build --no-cache --no-legacy-hydro-text --target "$abi" -I "$PWD" "$TMP/driver.asm" -o "$TMP/$abi"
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
