#!/usr/bin/env bash
# tests/test_std_tun.sh — Portable TUN facade (std/os/tun*) verification
# Covers:
#   1. Zero-byte import and public ABI constants on all 6 ABIs.
#   2. Strict contract/lint/format/pin-safe checks for facade + backends.
#   3. Emitted pin-safe contract proofs and Hydro FFI bindings on all 6 ABIs.
#   4. Cross-assembly of every backend and Windows PE import regions.
#   5. Unprivileged runtime lifecycle/error/packet-classifier checks on Linux
#      (sysv_x64 native + aapcs64 under QEMU) using independent packet fixtures.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_tun.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_tun.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & Public ABI Surface (All 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/tun.asm" as tun
assert tun.OK == 0
assert tun.ERR_IO == -5
assert tun.ERR_CLOSED == -9
assert tun.ERR_AGAIN == -11
assert tun.ERR_NOMEM == -12
assert tun.ERR_ACCESS == -13
assert tun.ERR_STATE == -16
assert tun.ERR_NO_DEVICE == -19
assert tun.ERR_INVAL == -22
assert tun.ERR_RANGE == -34
assert tun.ERR_UNSUPPORTED == -38
assert tun.STATE_CLOSED == 0
assert tun.STATE_OPEN == 0x54554E31
assert tun.BACKEND_LINUX == 1
assert tun.BACKEND_DARWIN == 2
assert tun.BACKEND_WINTUN == 3
assert tun.TUN_NONBLOCK == 1
assert tun.TUN_NAME_MAX == 63
assert tun.TUN_MAX_PACKET == 65535
assert tun.TUN_DEFAULT_RING == 0x400000
assert tun.TunConfig.SIZE == 32
assert tun.Tun.SIZE == 200
assert tun.Tun.native == 104
assert tun.Tun.name == 24
EOF
for abi in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import and public constants across all 6 ABIs."

echo "=== 2. Strict Contracts, Lint, Format & Pin-Safe (Facade + Backends) ==="
check_mod() {
	local targets="$1" file="$2" expected
	expected=$(awk -F, '{print NF}' <<< "$targets")
	local out
	out=$("$SAPPHIRE" check --target "$targets" --check-unemitted --contracts --lint --fmt --pin-safe "$file" 2>&1)
	if [ "$(grep -c '0 violated, 0 unproven, 0 findings' <<< "$out" || true)" -ne "$expected" ] || grep -qE 'error:|VIOLATED|UNPROVEN' <<< "$out"; then
		printf '%s\n' "$out"
		echo "FAIL: strict check failed for $file on $targets"
		exit 1
	fi
}
check_mod "sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64" "std/os/tun.asm"
check_mod "sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64" "std/os/tun_types.asm"
check_mod "sysv_x64,aapcs64" "std/os/tun_linux.asm"
check_mod "darwin_a64,darwin_x64" "std/os/tun_darwin.asm"
check_mod "win64_x64,win64_a64" "std/os/tun_win32.asm"
echo "PASS: all TUN modules clean across their target ABIs."

echo "=== 3. Emitted Pin-Safe Contract Proofs (All 6 ABIs) ==="
cat > "$TMP/pin_linux.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/tun.asm" as tun
org 0x400000
emit tun.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/pin_linux.asm" > "$TMP/pin_linux.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_linux.out"
if [ "$(grep -c '10 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_linux.out")" -ne 2 ]; then
	echo "FAIL: expected 10 proven TUN contracts on sysv_x64 and aapcs64"
	exit 1
fi

cat > "$TMP/pin_darwin.asm" <<'EOF'
pin rt @ darwin_a64:x28, darwin_x64:r15
import "std/os/tun.asm" as tun
org 0x100000000
emit tun.text
EOF
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts "$TMP/pin_darwin.asm" > "$TMP/pin_darwin.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_darwin.out"
if [ "$(grep -c '12 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_darwin.out")" -ne 2 ]; then
	echo "FAIL: expected 12 proven TUN contracts on darwin_a64 and darwin_x64"
	exit 1
fi

cat > "$TMP/pin_win64.asm" <<'EOF'
pin rt @ win64_x64:r15, win64_a64:x28
import "std/os/tun.asm" as tun
org 0x1000
emit tun.text
emit tun.iat
emit tun.idt
emit tun.rdata
EOF
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/pin_win64.asm" > "$TMP/pin_win64.out"
grep -E '^# (target:|check summary:)' "$TMP/pin_win64.out"
if [ "$(grep -c '17 proven, 0 violated, 0 unproven, 0 findings' "$TMP/pin_win64.out")" -ne 2 ]; then
	echo "FAIL: expected 17 proven TUN contracts on win64_x64 and win64_a64"
	exit 1
fi
echo "PASS: emitted pin-safe contracts proven across all 6 ABIs."

echo "=== 4. Hydro FFI Surface Check ==="
if [ -x "$HYDRO" ]; then
	cat > "$TMP/tun_ffi.hydro" <<'EOF'
import "std/os/tun.asm" as tun

region text
	export function check_tun_ffi(t: *tun.Tun): i64
		local c: tun.TunConfig
		local buf: [16]u8
		buf[0] = 97
		c.name = &buf[0] as u64
		c.tunnel_type = 0
		c.name_len = 1
		c.tunnel_type_len = 0
		c.flags = tun.TUN_NONBLOCK
		c.ring_capacity = 0
		local o: i64 = tun.open(t, &c)
		local s: i64 = tun.set_nonblock(t, 1 as u32)
		local n: isize = tun.name(t, &buf[0], 16)
		local r: isize = tun.read(t, &buf[0], 16)
		local w: isize = tun.write(t, &buf[0], 1)
		local p: u32 = tun.packet_family(&buf[0], 1)
		local x: i64 = tun.close(t)
		return o + s + (n as i64) + (r as i64) + (w as i64) + (p as i64) + x
	end
end
EOF
	"$HYDRO" check "$TMP/tun_ffi.hydro"
	echo "PASS: Hydro FFI annotations compile for the full TUN API."
else
	echo "SKIP: ./hydro not built"
fi

echo "=== 5. Cross-Assembly (All 6 ABIs + Emitted Regions) ==="
for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	case "$target" in
		sysv_x64|aapcs64)
			org="0x400000"
			emit_regions=$'emit tun.text'
			;;
		darwin_a64|darwin_x64)
			org="0x100000000"
			emit_regions=$'emit tun.text'
			;;
		win64_x64|win64_a64)
			org="0x1000"
			emit_regions=$'emit tun.text\nemit tun.iat\nemit tun.idt\nemit tun.rdata'
			;;
	esac
	{
		echo 'import "std/os/tun.asm" as tun'
		echo "org $org"
		printf '%s\n' "$emit_regions"
	} > "$TMP/root_${target}.asm"
	"$SAPPHIRE" build --target "$target" "$TMP/root_${target}.asm" -o "$TMP/tun_${target}.bin"
	sz=$(wc -c < "$TMP/tun_${target}.bin")
	if [ "$sz" -le 0 ]; then
		echo "FAIL: cross-assembled backend empty on $target"
		exit 1
	fi
	echo "  $target: $sz bytes assembled"
done
echo "PASS: all 6 target backends assemble with their emitted regions."

echo "=== 6. Generate Dual-Arch Runtime Suite (Fixtures + Unprivileged Lifecycle) ==="
python3 - "$ROOT/tests/fixtures/tun" "$TMP" <<'PY'
import pathlib, sys

fixture_dir = pathlib.Path(sys.argv[1])
tmp = pathlib.Path(sys.argv[2])

# Independent packet fixtures -> expected packet_family value.
fixtures = [
    ("ipv4_header.hex", 20, 4, 101),
    ("ipv4_udp.hex", 28, 4, 102),
    ("ipv6_header.hex", 40, 6, 103),
    ("ipv6_udp.hex", 48, 6, 104),
    ("ipv4_truncated.hex", 19, 0, 105),
    ("ipv6_truncated.hex", 39, 0, 106),
    ("bad_version.hex", 20, 0, 107),
    ("short_prefix.hex", 1, 0, 108),
]

lines = [
    "module_version 1, 0, 0",
    'import "std/os/tun.asm" as tun',
    "",
    "region text",
    "",
    "function _hexval(c: u8): u8",
    "    if c >= 0x30 and c <= 0x39 then",
    "        return c - 0x30",
    "    end",
    "    if c >= 0x61 and c <= 0x66 then",
    "        return (c - 0x61) + 10",
    "    end",
    "    if c >= 0x41 and c <= 0x46 then",
    "        return (c - 0x41) + 10",
    "    end",
    "    return 0xFF",
    "end",
    "",
    "function _from_hex(hex: *const u8, out: *u8): usize",
    "    local n: usize = 0",
    "    while hex[n * 2] ~= 0 do",
    "        local hi: u8 = _hexval(hex[n * 2])",
    "        local lo: u8 = _hexval(hex[n * 2 + 1])",
    "        local v: u16 = ((hi as u16) << 4) | (lo as u16)",
    "        out[n] = v as u8",
    "        n += 1",
    "    end",
    "    return n",
    "end",
    "",
    "export function check_fixtures(): i64",
    "    local buf: [64]u8",
    "    local n: usize = 0",
]
for name, size, expected, code in fixtures:
    hexstr = "".join((fixture_dir / name).read_text().split())
    if len(hexstr) != size * 2:
        raise SystemExit(f"fixture {name} has {len(hexstr) // 2} bytes, expected {size}")
    if expected == 4:
        expr = "tun.TUN_IPV4 as u32"
    elif expected == 6:
        expr = "tun.TUN_IPV6 as u32"
    else:
        expr = "0"
    lines += [
        f'    // {name}: {size} bytes -> packet_family {expected}',
        f'    n = _from_hex("{hexstr}", &buf[0])',
        f"    if n ~= {size} then return {code} end",
        f"    if tun.packet_family(&buf[0], n) ~= ({expr}) then",
        f"        return {code}",
        "    end",
    ]
# Negative pointer/length checks with a valid packet buffer.
valid = "".join((fixture_dir / "ipv4_header.hex").read_text().split())
lines += [
    f'    n = _from_hex("{valid}", &buf[0])',
    '    if tun.packet_family(0 as *const u8, n) ~= 0 then return 110 end',
    '    if tun.packet_family(&buf[0], 0) ~= 0 then return 111 end',
    "    return 0",
    "end",
    "",
    "end",
]
(tmp / "fixture_checks.hydro").write_text("\n".join(lines) + "\n")

driver = '''module_version 1, 0, 0
import "std/os/tun.asm" as tun
import "fixture_checks.asm" as fix

region text

function _eq(a: *const u8, b: *const u8, n: usize): bool
	local i: usize = 0
	while i < n do
		if a[i] ~= b[i] then
			return false
		end
		i += 1
	end
	return true
end

function _zero_tun(t: *tun.Tun)
	t.handle = 0
	t.session = 0
	t.event = 0
	t.flags = 0
	t.state = 0
	t.backend = 0
	t.reserved0 = 0
end

export function run(): i64
	local tunh: tun.Tun
	local cfg: tun.TunConfig
	local names: [16]u8
	local bad: [16]u8
	local out: [64]u8
	local pkt: [64]u8
	local i: usize = 0
	local src: *const u8 = "saptun0"
	while i < 7 do
		names[i] = src[i]
		i += 1
	end
	i = 0
	src = "bad/name"
	while i < 8 do
		bad[i] = src[i]
		i += 1
	end

	_zero_tun(&tunh)
	cfg.name = &names[0] as u64
	cfg.tunnel_type = 0
	cfg.name_len = 7
	cfg.tunnel_type_len = 0
	cfg.flags = tun.TUN_NONBLOCK
	cfg.ring_capacity = 0

	// ---- 1. Closed-handle lifetime semantics (no OS access) ----
	if tun.read(&tunh, &pkt[0], 64) ~= (tun.ERR_CLOSED as isize) then return 10 end
	if tun.write(&tunh, &pkt[0], 20) ~= (tun.ERR_CLOSED as isize) then return 11 end
	if tun.name(&tunh, &out[0], 64) ~= (tun.ERR_CLOSED as isize) then return 12 end
	if tun.set_nonblock(&tunh, 1) ~= tun.ERR_CLOSED then return 13 end
	if tun.close(&tunh) ~= tun.OK then return 14 end

	// ---- 2. Invalid arguments/config validation before any OS open ----
	if tun.open(0 as *tun.Tun, &cfg) ~= tun.ERR_INVAL then return 20 end
	if tun.open(&tunh, 0 as *tun.TunConfig) ~= tun.ERR_INVAL then return 21 end
	if tun.read(0 as *tun.Tun, &pkt[0], 64) ~= (tun.ERR_INVAL as isize) then return 22 end

	cfg.flags = 0x80
	if tun.open(&tunh, &cfg) ~= tun.ERR_INVAL then return 23 end
	if tunh.state ~= 0 then return 24 end
	cfg.flags = tun.TUN_NONBLOCK

	cfg.name_len = 64
	if tun.open(&tunh, &cfg) ~= tun.ERR_INVAL then return 25 end
	cfg.name_len = 7

	cfg.name = 0
	if tun.open(&tunh, &cfg) ~= tun.ERR_INVAL then return 26 end
	cfg.name = &names[0] as u64

	cfg.name = &bad[0] as u64
	cfg.name_len = 8
	if tun.open(&tunh, &cfg) ~= tun.ERR_INVAL then return 27 end
	if tunh.state ~= 0 then return 28 end
	cfg.name = &names[0] as u64
	cfg.name_len = 7

	// Guard an already-open handle without clobbering it.
	_zero_tun(&tunh)
	tunh.state = tun.STATE_OPEN
	if tun.open(&tunh, &cfg) ~= tun.ERR_STATE then return 30 end
	if tunh.state ~= (tun.STATE_OPEN as u32) then return 31 end
	if tunh.handle ~= 0 then return 32 end
	_zero_tun(&tunh)

	// ---- 3. Real open attempt: fails safely unprivileged, exercises
	//         handle/state/I/O validation if the host permits TUN creation. ----
	local opened: i64 = tun.open(&tunh, &cfg)
	if opened == 0 then
		if tunh.state ~= (tun.STATE_OPEN as u32) then return 50 end
		if tunh.backend ~= (tun.BACKEND_LINUX as u32) then return 51 end
		if tunh.handle < 0 then return 52 end
		if (tunh.flags & (tun.TUN_NONBLOCK as u32)) == 0 then return 53 end

		local nl: isize = tun.name(&tunh, &out[0], 64)
		if nl ~= 7 then return 54 end
		if not _eq(&out[0], &names[0], 7) then return 55 end
		if tun.name(&tunh, &out[0], 0) ~= (tun.ERR_RANGE as isize) then return 56 end
		if tun.name(&tunh, 0 as *u8, 64) ~= (tun.ERR_INVAL as isize) then return 57 end

		if tun.set_nonblock(&tunh, 0) ~= tun.OK then return 58 end
		if (tunh.flags & (tun.TUN_NONBLOCK as u32)) ~= 0 then return 59 end
		if tun.set_nonblock(&tunh, 1) ~= tun.OK then return 60 end
		if (tunh.flags & (tun.TUN_NONBLOCK as u32)) == 0 then return 61 end

		if tun.read(&tunh, &pkt[0], 64) ~= (tun.ERR_AGAIN as isize) then return 62 end
		if tun.read(&tunh, 0 as *u8, 64) ~= (tun.ERR_INVAL as isize) then return 63 end
		if tun.read(&tunh, &pkt[0], 0) ~= (tun.ERR_INVAL as isize) then return 64 end
		if tun.write(&tunh, 0 as *const u8, 20) ~= (tun.ERR_INVAL as isize) then return 65 end
		if tun.write(&tunh, &pkt[0], 0) ~= (tun.ERR_INVAL as isize) then return 66 end
		if tun.write(&tunh, &pkt[0], 65536) ~= (tun.ERR_INVAL as isize) then return 67 end

		// Double open must reject without disturbing the live handle.
		if tun.open(&tunh, &cfg) ~= tun.ERR_STATE then return 68 end
		if tunh.state ~= (tun.STATE_OPEN as u32) then return 69 end

		if tun.close(&tunh) ~= tun.OK then return 70 end
		if tunh.state ~= 0 or tunh.handle ~= 0 then return 71 end
		if tun.read(&tunh, &pkt[0], 64) ~= (tun.ERR_CLOSED as isize) then return 72 end
		if tun.close(&tunh) ~= tun.OK then return 73 end
	else
		if opened ~= tun.ERR_ACCESS then
			if opened ~= tun.ERR_NO_DEVICE then
				if opened ~= tun.ERR_IO then
					if opened ~= tun.ERR_STATE then return 40 end
				end
			end
		end
		if tunh.state ~= 0 then return 41 end
		if tunh.handle ~= 0 then return 42 end
		if tunh.session ~= 0 then return 43 end
		if tunh.event ~= 0 then return 44 end
		if tun.read(&tunh, &pkt[0], 64) ~= (tun.ERR_CLOSED as isize) then return 45 end
		if tun.close(&tunh) ~= tun.OK then return 46 end
	end

	// ---- 4. Packet fixtures ----
	local frc: i64 = fix.check_fixtures()
	if frc ~= 0 then return frc end
	return 0
end

end
'''
(tmp / "driver.hydro").write_text(driver)
PY

"$HYDRO" check "$TMP/fixture_checks.hydro" -I "$TMP"
"$HYDRO" compile --reproducible "$TMP/fixture_checks.hydro" -I "$TMP" -o "$TMP/fixture_checks.asm"
"$HYDRO" check "$TMP/driver.hydro" -I "$TMP"
"$HYDRO" compile --reproducible "$TMP/driver.hydro" -I "$TMP" -o "$TMP/driver.asm"

cat > "$TMP/root.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/os/tun.asm" as tun
import "$TMP/driver.asm" as driver
import "$TMP/fixture_checks.asm" as fix

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

exit_now:
	do
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke driver.run
		a0 := r0
		invoke exit_now
	end

emit tun.text
EOF
if grep -q '^region rodata' "$TMP/driver.asm"; then echo "emit driver.rodata" >> "$TMP/root.asm"; fi
if grep -q '^region rodata' "$TMP/fixture_checks.asm"; then echo "emit fix.rodata" >> "$TMP/root.asm"; fi
cat >> "$TMP/root.asm" <<'EOF'
emit driver.text
emit fix.text

text_end:
align 0x1000
mem_end:
EOF

if [ "$X64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target sysv_x64 "$TMP/root.asm" -o "$TMP/tun_rt_x64"
	chmod +x "$TMP/tun_rt_x64"
	set +e
	run_x64 "$TMP/tun_rt_x64"
	rc_x64=$?
	set -e
	if [ "$rc_x64" -ne 0 ]; then
		echo "FAIL: sysv_x64 unprivileged TUN runtime returned $rc_x64"
		exit 1
	fi
	echo "PASS: sysv_x64 unprivileged lifecycle + packet fixtures runtime passed."
else
	echo "SKIP: no x86_64 runtime runner"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/root.asm" -o "$TMP/tun_rt_a64"
	chmod +x "$TMP/tun_rt_a64"
	set +e
	run_a64 "$TMP/tun_rt_a64"
	rc_a64=$?
	set -e
	if [ "$rc_a64" -ne 0 ]; then
		echo "FAIL: aapcs64 unprivileged TUN runtime returned $rc_a64"
		exit 1
	fi
	echo "PASS: aapcs64 unprivileged lifecycle + packet fixtures runtime passed."
else
	echo "SKIP: no aarch64 runtime runner"
fi

echo "ALL TESTS PASSED: tests/test_std_tun.sh"
