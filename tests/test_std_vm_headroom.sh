#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
sap=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fixture() {
	local root=$tmp/$1
	mkdir -p "$root/proc/self" "$root/sys/fs/cgroup"
	printf 'MemTotal: 64 kB\nMemAvailable: 32 kB\n' > "$root/proc/meminfo"
	printf 'VmSize:\t8 kB\nVmData:\t2 kB\n' > "$root/proc/self/status"
	printf 'Max address space   %s unlimited bytes\nMax data size  %s unlimited bytes\n' "${2:-unlimited}" "${3:-unlimited}" > "$root/proc/self/limits"
	printf '0::/\n' > "$root/proc/self/cgroup"
}
group() {
	local dir=$tmp/$1/sys/fs/cgroup/$2
	mkdir -p "$dir"
	echo "$3" > "$dir/memory.max"
	echo "$4" > "$dir/memory.current"
}
fixture free
group free '' max 0
fixture limited 12288 4096
fixture exhausted 100 2048
fixture nested
printf '0::/slice/leaf\n' > "$tmp/nested/proc/self/cgroup"
group nested slice/leaf 5000 20
group nested slice 10000 9900
group nested '' 8000 7000
fixture root
echo '0::/leaf' > "$tmp/root/proc/self/cgroup"
group root leaf max 4
group root '' 64 65
fixture v1
printf '0::/ignored\n5:cpu,memory,io:/task\n' > "$tmp/v1/proc/self/cgroup"
legacy=$tmp/v1/sys/fs/cgroup/memory
mkdir -p "$legacy/task"
echo 9223372036854771712 > "$legacy/task/memory.limit_in_bytes"
echo 32 > "$legacy/task/memory.usage_in_bytes"
echo 8192 > "$legacy/memory.limit_in_bytes"
echo 8000 > "$legacy/memory.usage_in_bytes"
fixture bad
group bad '' 18446744073709551616 0
printf 'MemTotal: 18446744073709551615 kB\nMemAvailable: 1 MB\n' > "$tmp/bad/proc/meminfo"
printf 'Max address space 123oops\nMax data size -1\n' > "$tmp/bad/proc/self/limits"
fixture unreadable
group unreadable '' 120 10
# A directory fails read even under privileged test runners.
rm "$tmp/unreadable/sys/fs/cgroup/memory.current"
mkdir "$tmp/unreadable/sys/fs/cgroup/memory.current"
fixture zero
printf 'MemAvailable: 0 kB\n' > "$tmp/zero/proc/meminfo"
cat > "$tmp/cases.hydro" <<EOF
import "std/os/vm.hydro" as vm
import "std/os/vm.asm" as raw
region text
export function run(): i64
	local h: vm.Headroom
	if vm.headroom(&h) ~= 0 or h.host_total.status ~= vm.OBSERVED or h.host_total.bytes == 0 or h.host_available.status ~= vm.OBSERVED then return 1 end
	if h.address_used.status ~= vm.OBSERVED or h.data_used.status ~= vm.OBSERVED or h.address_limit.status == vm.UNKNOWN or h.data_limit.status == vm.UNKNOWN then return 2 end
	local initial = h.address_used.bytes
	for i in 1 ..< 5 do
		local amount = (i as usize) * 1048576
		local data = raw.alloc_rw(amount)
		if data as usize == 0 then return 3 end
		for j in 0 ..< amount / 4096 do data[j * 4096] = 1 end
		if vm.headroom(&h) ~= 0 or h.remaining.status ~= vm.OBSERVED or h.remaining.bytes > h.host_available.bytes or h.address_used.bytes < initial + (amount as u64) then return 4 end
		if raw.free(data, amount) ~= 0 then return 5 end
	end
	if vm.headroom_at(&h, "$tmp/free") ~= 0 or h.host_total.bytes ~= 65536 or h.remaining.bytes ~= 32768 or h.container_remaining.status ~= vm.UNLIMITED or h.container_used.status ~= vm.OBSERVED or h.container_used.bytes ~= 0 then return 6 end
	if vm.headroom_at(&h, "$tmp/limited") ~= 0 or h.address_limit.bytes ~= 12288 or h.address_used.bytes ~= 8192 or h.data_used.bytes ~= 2048 or h.remaining.bytes ~= 2048 then return 7 end
	if vm.headroom_at(&h, "$tmp/nested") ~= 0 or h.container_limit.bytes ~= 10000 or h.container_used.bytes ~= 9900 or h.remaining.bytes ~= 100 or h.container_remaining.status ~= vm.OBSERVED then return 8 end
	if vm.headroom_at(&h, "$tmp/root") ~= 0 or h.container_remaining.status ~= vm.OBSERVED or h.remaining.bytes ~= 0 then return 9 end
	if vm.headroom_at(&h, "$tmp/v1") ~= 0 or h.container_remaining.bytes ~= 192 or h.remaining.bytes ~= 192 then return 10 end
	if vm.headroom_at(&h, "$tmp/exhausted") ~= 0 or h.remaining.status ~= vm.OBSERVED or h.remaining.bytes ~= 0 then return 11 end
	if vm.headroom_at(&h, "$tmp/unreadable") ~= 0 or h.container_limit.bytes ~= 120 or h.container_used.status ~= vm.UNKNOWN or h.container_remaining.status ~= vm.UNKNOWN then return 12 end
	if vm.headroom_at(&h, "$tmp/bad") ~= 0 or h.host_total.status ~= vm.UNKNOWN or h.remaining.status ~= vm.UNKNOWN or h.address_limit.status ~= vm.UNKNOWN or h.container_limit.status ~= vm.UNKNOWN then return 13 end
	if vm.headroom_at(&h, "$tmp/zero") ~= 0 or h.host_available.status ~= vm.OBSERVED or h.remaining.bytes ~= 0 then return 14 end
	if vm.headroom_at(&h, "$tmp/missing") ~= 0 or h.remaining.status ~= vm.UNKNOWN or h.host_available.status ~= vm.UNKNOWN or h.container_limit.status ~= vm.UNKNOWN then return 15 end
	return 0
end
end
EOF
cat > "$tmp/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/vm.hydro" as vm
import "std/os/vm.asm" as raw
import "cases.hydro" as app
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=app.run)
emit raw.text
emit vm.text_headroom
emit app.text
emit app.rodata
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
for abi in sysv_x64 aapcs64; do
	"$sap" build -t "$abi" "$tmp/main.asm" -o "$tmp/$abi"
	chmod +x "$tmp/$abi"
	if [[ $abi == sysv_x64 ]]; then run_x64 "$tmp/$abi"; else run_a64 "$tmp/$abi"; fi
	echo "PASS: $abi live pressure and memory fixtures"
done
cat > "$tmp/emit.asm" <<'EOF'
import "std/os/vm.asm" as vm
emit vm.text_headroom
if_abi win64
	emit vm.iat
	emit vm.idt
	emit vm.rdata
end
EOF
for abi in darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$sap" build -t "$abi" "$tmp/emit.asm" -o "$tmp/$abi"
done
cat > "$tmp/windows.hydro" <<'EOF'
import "std/os/vm.hydro" as vm
region text
export function run(): i64
	local h: vm.Headroom
	if vm.headroom(&h) ~= 0 or h.host_total.status ~= vm.OBSERVED or h.host_total.bytes == 0 then return 1 end
	if h.host_available.status ~= vm.OBSERVED or h.remaining.status ~= vm.OBSERVED or h.remaining.bytes > h.host_available.bytes then return 2 end
	if h.address_used.status ~= vm.OBSERVED or h.address_used.bytes > h.address_limit.bytes then return 3 end
	if h.container_limit.status ~= vm.STATUS_UNSUPPORTED or h.data_limit.status ~= vm.STATUS_UNSUPPORTED then return 4 end
	return 0
end
end
EOF
cat > "$tmp/windows.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/vm.hydro" as vm
import "windows.hydro" as app
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end, rdata_start=text_end, rdata_end=mem_end, import_rva=idt_start, import_size=idt_end - idt_start, iat_rva=text_end, iat_size=idt_start - text_end)
emit host.start_main(entry_fn=app.run)
emit vm.text_headroom
emit app.text
align host.PAGE_SIZE
text_end:
emit vm.iat
idt_start:
emit vm.idt
fill 20, 0
idt_end:
emit vm.rdata
align host.PAGE_SIZE
mem_end:
EOF
"$sap" build -t win64_x64 "$tmp/windows.asm" -o "$tmp/windows.exe"
if command -v wine >/dev/null; then WINEDEBUG=-all wine "$tmp/windows.exe"; else echo 'SKIP: Wine unavailable'; fi
