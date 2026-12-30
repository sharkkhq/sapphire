#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cli=${DEFOGGER:-./defogger}
"$cli" attach --help > "$tmp/attach"
grep -Fq 'attach --debug PID' "$tmp/attach"
"$cli" allocation --help > "$tmp/help" 2> "$tmp/errors"
test ! -s "$tmp/errors"
grep -Fq 'allocation start vm|heap' "$tmp/help"
grep -Fq 'skip MODULE.dll' "$tmp/help"

# Supply only the process boundary: a synthetic committed stack with code
# addresses. The actual Windows entry/return, maps and report code runs on Linux.
win=defogger/target/windows
mkdir -p "$tmp/$win"
ln -s "$PWD/tools/defogger/wb" "$tmp/defogger/wb"
ln -s "$PWD/tools/$win/"{maps,allocation}.hydro "$tmp/$win/"
sed '/^region text/,$d' "tools/$win/process.asm" > "$tmp/$win/process.asm"
cat >> "$tmp/$win/process.asm" <<'EOF'
region text
read:
	mov rax, rcx
	mov rdi, rdx
.copy:
	mov dl, [rsi]
	mov [rdi], dl
	inc rsi
	inc rdi
	dec rcx
	jnz .copy
	ret
query:
	mov qword [rdx + MemoryRegion.base], 0
	mov qword [rdx + MemoryRegion.size], 0x1000000
	mov dword [rdx + MemoryRegion.state], 0x1000
	mov dword [rdx + MemoryRegion.protect], 0x20
	mov eax, MemoryRegion.SIZE
	ret
peb32:
snapshot_threads:
thread_first:
thread_next:
open_thread:
thread_teb:
detach:
	xor eax, eax
	ret
end
EOF
cat > "$tmp/cases.hydro" <<'EOF'
import "defogger/target/windows/allocation.hydro" as alloc
import "defogger/wb/buf.hydro" as wb
region text
function image(a: *alloc.Tracker, base: u64, name: *const u8): bool
	local m: [4]u64
	m[0] = base
	m[1] = base + 256
	m[2] = a.images.names.len
	m[3] = wb.cstr_len(name)
	return wb.db_push_cstr(&a.images.names, name) and wb.db_push_bytes(&a.images.modules, &m[0] as *const u8, 32)
end
function record(a: *alloc.Tracker, words: *u32, pc: u32, outer: u32, amount: u32): bool
	local call: alloc.Call
	local addr = words as u32
	words[0] = 0x1100
	words[3] = amount
	words[4] = addr + 24
	words[5] = 0x1200
	words[6] = addr + 32
	words[7] = pc
	words[8] = 0
	words[9] = outer
	if alloc.enter(a, 0, &call, alloc.HEAP_ALLOC, addr, addr + 16) ~= words[0] then return false end
	return not alloc.returned(a, &call, 0, (a.next_id + 1) as u32, 0 as *wb.DynBuf)
end
export function run(words: *u32): i64
	local a: alloc.Tracker
	local out: wb.DynBuf
	a.depth = 4
	if not image(&a, 0x1100, "System32/KeRnelBase.dll") or not image(&a, 0x1200, "Wrapper.DLL") or not image(&a, 0x1300, "vcruntime140_1.dll") then return 1 end
	if not wb.db_push_cstr(&a.skipped, "wrapper.dll") or not wb.db_push_u8(&a.skipped, 0) then return 2 end
	if not record(&a, words, 0x2100, 0x3100, 5) or not record(&a, words, 0x2200, 0, 50) then return 3 end
	if not record(&a, words, 0x2100, 0x3200, 10) or not record(&a, words, 0x2300, 0, 15) then return 4 end
	if not record(&a, words, 0x1300, 0, 1) or not alloc.report(&a, 0, &out) then return 5 end
	local expected: *const u8 = "caller=0x00002200 count=1 bytes=50\ncaller=0x00002100 count=2 bytes=15 via=0x00003100\ncaller=0x00002300 count=1 bytes=15\ncaller=unknown count=1 bytes=1\nlive=5 bytes=81 pending=0 dropped=0 failures=0\nNote: NtAllocateVirtualMemoryEx and mapped files are not tracked.\nend\n"
	if not wb.span_eq_cstr(out.ptr, out.len, expected) then return 6 end
	return 0
end
end
EOF
cat > "$tmp/test.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/vm.asm" as vm
import "std/ds/hashmap.hydro" as hm
import "defogger/wb/buf.hydro" as wb
import "defogger/target/windows/process.asm" as proc
import "defogger/target/windows/maps.hydro" as maps
import "defogger/target/windows/allocation.hydro" as alloc
import "cases.hydro" as cases
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=run)
run:
	lea rdi, [rip + words]
	jmp cases.run
emit vm.text
emit hm.text
emit wb.text
emit proc.text
emit maps.text
emit maps.rodata
emit alloc.text
emit alloc.rodata
emit cases.text
emit cases.rodata
align host.PAGE_SIZE
text_end:
emit host.footer
words:
fill 40, 0
mem_end:
EOF
sap=$(realpath "${SAPPHIRE:-./sapphire}")
printf '[packages]\ndefogger = "defogger"\n' > "$tmp/sapphire.toml"
(cd "$tmp" && "$sap" build -t sysv_x64 -S "$OLDPWD/std" test.asm -o test)
chmod +x "$tmp/test"
"$tmp/test"
echo 'PASS: WOW64 help, caller filtering, grouping, stable byte order and coverage'
