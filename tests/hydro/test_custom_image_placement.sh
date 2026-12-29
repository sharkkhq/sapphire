#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
cd "$(dirname "$0")/../.."
source tests/test_common.sh
sap=$(realpath "${SAPPHIRE:-./sapphire}")
hydro=$(realpath "${HYDRO:-./hydro}")
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR

cat >"$d/app.hydro" <<'EOF'
import "layout.asm" as layout
region text, exec, align=16
	export function start(argc: u64, argv: *const u8, envp: *const u8): i64
		return layout.run() as i64
	end
end
EOF
cat >"$d/layout.asm" <<'EOF'
import "std/host_exe.asm" as host
module_version 1, 0, 0
// hydro: function run(): u64
contract run
	inputs none
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_net 0
end
region text, exec, align=16
run:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		addr @a0, asset_start
		movi @a1, 64
		t0 := a0
		t0 &= 63
		if t0 ~= 0 then
			r0 = 1
			ret
		end
		movi @t0, asset_end - asset_start
		if t0 ~= 5 then
			r0 = 2
			ret
		end
		movi @t0, data_end - data_start
		if t0 ~= 8 then
			r0 = 3
			ret
		end
		addr @a1, scratch
		t0 = mem64[a1]
		if t0 ~= 0 then
			r0 = 4
			ret
		end
		t0 = mem8[a0]
		if t0 ~= 0x51 then
			r0 = 5
			ret
		end
		addr @a1, data_start
		t0 = mem64[a1]
		movi @t1, 0x1234
		if t0 ~= t1 then
			r0 = 6
			ret
		end
		t0 = 0x42
		mem64[a1] = t0
		addr @a1, scratch
		mem64[a1] = t0
		r0 = 0
		ret
	end
end
region asset, alloc, align=64
asset_start:
	byte 0x51, 0x52, 0x53, 0x54, 0x55
asset_end:
end
region state, write, align=8
data_start:
	qword 0x1234
data_end:
end
region storage, nobits, align=16
scratch:
	reserve u8[64]
end
if_abi win64
	dll_import native, "KERNEL32.dll"
		GetCurrentProcessId
	end
end
region tables
	if_abi win64
		align 8
		idt_start:
		emit native_idt
		fill 20, 0
		idt_end:
		align 8
		iat_start:
		emit native_iat
		iat_end:
		emit native_rdata
	end
end
if_abi win64
	alias idt_alias = idt_start
end
EOF
cat >"$d/root.hydro" <<'EOF'
import "app.hydro" as app
import "layout.asm" as layout
link layout.asset_start
link layout.data_start
link layout.scratch
image
	entry = app.start
	align = 4096
	imports = layout.tables
	import_start = layout.idt_start
	import_end = layout.idt_end
	iat_start = layout.iat_start
	iat_end = layout.iat_end
end
EOF
# Use an equivalent explicit layout without the Hydro image builder.
cat >"$d/explicit.asm" <<'EOF'
import "std/host_exe.asm" as host
import "app.hydro" as app
import "layout.asm" as layout
org host.ORG_BASE
if_abi linux
	emit host.header_custom(entry=host._start, text_end=text_end, rodata_end=rodata_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
elseif_abi darwin
	emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
else
	emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end, rdata_start=rodata_start, rdata_end=rodata_end, import_rva=layout.idt_start, import_size=layout.idt_end - layout.idt_start, iat_rva=layout.iat_start, iat_size=layout.iat_end - layout.iat_start)
end
emit host.start_main(entry_fn=app.start)
link app.start as image
link layout.asset_start as image
link layout.data_start as image
link layout.scratch as image
emit image.text
text_end:
align 4096
rodata_start:
emit image.rodata
emit layout.tables
rodata_end:
align 4096
data_start:
emit image.data
if_abi win64
	align 0x200
end
data_end:
emit image.bss
mem_end:
EOF

for target in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	args=(-t "$target" --no-cache)
	cp "$d/root.hydro" "$d/root-$target.hydro"
	cp "$d/explicit.asm" "$d/explicit-$target.asm"
	if [[ $target == darwin_a64 ]]; then
		sed -i 's/4096/16384/g' "$d/root-$target.hydro" "$d/explicit-$target.asm"
	fi
	if [[ $target != win64_* ]]; then
		sed -i '/^\s*\(import_start\|import_end\|iat_start\|iat_end\) =/d' "$d/root-$target.hydro"
	fi
	"$sap" check "${args[@]}" "$d/root-$target.hydro" >"$d/check-$target" 2>&1
	for variant in first again explicit; do
		input=root-$target.hydro
		if [[ $variant == explicit ]]; then input=explicit-$target.asm; fi
		"$sap" build "${args[@]}" --map "$d/$variant-$target.map" --link-report "$d/$variant-$target.plan" "$d/$input" -o "$d/$variant-$target"
	done
	cmp "$d/first-$target" "$d/again-$target"
	cmp "$d/first-$target" "$d/explicit-$target"
	cmp "$d/first-$target.plan" "$d/again-$target.plan"
	grep -q 'region layout.asset .*section=rodata' "$d/first-$target.plan"
	grep -q 'region layout.state .*section=data' "$d/first-$target.plan"
	grep -q 'region layout.storage .*section=bss' "$d/first-$target.plan"
	chmod +x "$d/first-$target"
done

python3 - "$d" <<'PY'
import pathlib, struct, sys
p = pathlib.Path(sys.argv[1])
def u16(b, i): return struct.unpack_from('<H', b, i)[0]
def u32(b, i): return struct.unpack_from('<I', b, i)[0]
def u64(b, i): return struct.unpack_from('<Q', b, i)[0]
for target, machine in [('sysv_x64',62),('aapcs64',183)]:
    b=(p/('first-'+target)).read_bytes()
    assert b[:7] == b'\x7fELF\2\1\1' and u16(b,18) == machine
    assert u16(b,56) == 4 and u64(b,32) == 64
    segs=[]
    for i in range(4):
        o=64+i*56
        segs.append((u32(b,o),u32(b,o+4),u64(b,o+8),u64(b,o+16),u64(b,o+32),u64(b,o+40),u64(b,o+48)))
    text, ro, data, stack=segs
    assert text[:2] == (1,5) and ro[:2] == (1,4) and data[:2] == (1,6) and stack[:2] == (0x6474e551,6)
    assert text[3] == 0x400000 and text[3] <= u64(b,24) < text[3]+text[4]
    assert ro[2] == ro[3]-0x400000 and ro[2] % 4096 == 0 and ro[4] == 5
    assert data[2] == data[3]-0x400000 and data[2] % 4096 == 0 and data[4] == 8 and data[5] == 80
    assert ro[3]+ro[4] <= data[3] and u64(b,data[2]) == 0x1234
    assert b[ro[2]:ro[2]+5] == b'\x51\x52\x53\x54\x55' and len(b) == data[2]+8
    print(target+': RX/RO/RW/BSS, header and entry PASS')
for target, machine in [('win64_x64',0x8664),('win64_a64',0xaa64)]:
    b=(p/('first-'+target)).read_bytes(); nt=u32(b,60); opt=nt+24
    assert b[:2] == b'MZ' and b[nt:nt+4] == b'PE\0\0' and u16(b,nt+4) == machine
    entry=u32(b,opt+16); sections=[]
    for i in range(3):
        o=opt+u16(b,nt+20)+i*40
        sections.append((b[o:o+8].rstrip(b'\0'),u32(b,o+8),u32(b,o+12),u32(b,o+16),u32(b,o+20),u32(b,o+36)))
    text, ro, data=sections
    assert text[0] == b'.text' and text[-1] == 0x60000020 and text[2] <= entry < text[2]+text[1]
    assert ro[0] == b'.rdata' and ro[-1] == 0x40000040 and data[0] == b'.data' and data[-1] == 0xc0000040
    assert data[3] == 0x200 and data[1] == 4096 and b'GetCurrentProcessId' in b and b'KERNEL32.dll' in b
    assert u32(b,opt+36) == 0x200 and all(s[3] % 0x200 == 0 for s in sections)
    assert len(b) == data[4]+data[3]
    imp, size=u32(b,opt+120),u32(b,opt+124); iat, isize=u32(b,opt+208),u32(b,opt+212)
    assert imp == ro[2]+8 and size == 40 and iat > imp and isize == 16
    assert u64(b,iat) == u64(b,u32(b,imp)) and b'GetCurrentProcessId' in b[u64(b,iat):]
    assert b[ro[4]:ro[4]+5] == b'\x51\x52\x53\x54\x55'
    print(target+': RX/RO/RW/BSS, import/IAT directories and entry PASS')
for target in ['darwin_x64','darwin_a64']:
    b=(p/('first-'+target)).read_bytes(); assert u32(b,0) == 0xfeedfacf
    assert b'libSystem.B.dylib' in b
    print(target+': Mach-O and native libSystem import PASS')
PY

if [[ $X64_CAN_RUN == 1 ]]; then run_x64 "$d/first-sysv_x64"; fi
if [[ -n $A64_QEMU || $HOST_ARCH == aarch64 ]]; then run_a64 "$d/first-aapcs64"; fi

reject() {
	local message=$1; shift
	if "$sap" "$@" >"$d/error" 2>&1; then echo "unexpected success: $*" >&2; exit 1; fi
	if ! grep -Fq "$message" "$d/error"; then cat "$d/error" >&2; exit 1; fi
}
for alignment in 0 3 64 8388608 0x8000000000000000; do
	sed "s/align = 4096/align = $alignment/" "$d/root.hydro" >"$d/bad.hydro"
	if [[ $alignment == 8388608 || $alignment == 0x8000000000000000 ]]; then
		reject 'at most 0x400000' check -t sysv_x64 "$d/bad.hydro"
	else
		reject 'alignment must be a positive power of two' check -t sysv_x64 "$d/bad.hydro"
	fi
done
sed '/import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d; s/align = 4096/align = 0x400000/' "$d/root.hydro" >"$d/bad.hydro"
"$sap" check -t sysv_x64 "$d/bad.hydro" >"$d/check-max-align" 2>&1
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64; do
	if [[ $target == darwin_a64 ]]; then
		sed 's/align = 4096/align = 16384/' "$d/root.hydro" >"$d/bad.hydro"
	else
		cp "$d/root.hydro" "$d/bad.hydro"
	fi
	reject 'image directory references are only supported on Windows' check -t "$target" "$d/bad.hydro"
done
for field in import_start import_end iat_start iat_end; do
	sed "/^\s*imports =/d; /$field =/!{ /import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d; }" "$d/root.hydro" >"$d/bad.hydro"
	reject 'image directory references require imports' check -t win64_x64 "$d/bad.hydro"
done
sed '/^\s*imports =/d; /import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d' "$d/root.hydro" >"$d/bad.hydro"
"$sap" check -t win64_x64 "$d/bad.hydro" >"$d/check-no-imports" 2>&1
sed '/import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d; s/layout.asset_start/layout.absent/' "$d/root.hydro" >"$d/bad.hydro"
reject 'unresolved reference' check -t sysv_x64 "$d/bad.hydro"
sed '/import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d; s/entry = app.start/entry = app.absent/' "$d/root.hydro" >"$d/bad.hydro"
reject 'unresolved image symbol or region' check -t sysv_x64 "$d/bad.hydro"
sed '/import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d; s/entry = app.start/entry = layout.asset_start/' "$d/root.hydro" >"$d/bad.hydro"
reject 'image entry must reference executable code' check -t sysv_x64 "$d/bad.hydro"
if [[ -x $hydro ]]; then
	if "$hydro" compile "$d/root.hydro" -o "$d/legacy.asm" >"$d/error" 2>&1; then exit 1; fi
	grep -Fq 'image placement requires direct sapphire build' "$d/error"
fi
sed '/iat_end =/d' "$d/root.hydro" >"$d/bad.hydro"
reject 'Windows image imports require' check -t win64_x64 "$d/bad.hydro"
sed 's/import_end = layout.idt_end/import_end = layout.idt_start/; s/import_start = layout.idt_start/import_start = layout.idt_end/' "$d/root.hydro" >"$d/bad.hydro"
reject 'end >= start' check -t win64_x64 "$d/bad.hydro"
sed 's/import_start = layout.idt_start/import_start = layout.asset_start/' "$d/root.hydro" >"$d/bad.hydro"
reject 'endpoints must be labels in the imports region' check -t win64_x64 "$d/bad.hydro"
sed 's/import_start = layout.idt_start/import_start = layout.idt_alias/' "$d/root.hydro" >"$d/bad.hydro"
"$sap" check -t win64_x64 "$d/bad.hydro" >"$d/check-alias" 2>&1
sed 's/region asset, alloc, align=64/region asset, exec, write, align=64/' "$d/layout.asm" >"$d/bad.asm"
mkdir -p "$d/bad"
cp "$d/app.hydro" "$d/root.hydro" "$d/bad/"
sed 's/import "layout.asm"/import "bad.asm"/' "$d/root.hydro" >"$d/bad/root.hydro"
sed 's/import "layout.asm"/import "bad.asm"/' "$d/app.hydro" >"$d/bad/app.hydro"
cp "$d/bad.asm" "$d/bad/bad.asm"
sed '/import_start =/d; /import_end =/d; /iat_start =/d; /iat_end =/d' "$d/bad/root.hydro" >"$d/bad/linux.hydro"
reject 'conflicting attributes' check -t sysv_x64 "$d/bad/linux.hydro"
sed 's/region tables/region tables, exec/' "$d/layout.asm" >"$d/bad/bad.asm"
reject 'image imports must be read-only file-backed data' check -t sysv_x64 "$d/bad/linux.hydro"
sed 's/region tables/region tables, address=0x400000/' "$d/layout.asm" >"$d/bad/bad.asm"
reject 'image imports must be read-only file-backed data' check -t win64_x64 "$d/bad/root.hydro"
cat >"$d/overlap.asm" <<'EOF'
region left, address=0x400000
	reserve u8[32]
end
region right, address=0x400010
	reserve u8[32]
end
EOF
reject 'overlapping address regions' check -t sysv_x64 "$d/overlap.asm"
cat >"$d/file_overlap.asm" <<'EOF'
org 0x400000
byte 1
region storage, address=0x400000
	reserve u8[8]
end
EOF
reject 'overlapping address regions or file-backed placement' check -t sysv_x64 "$d/file_overlap.asm"
for target in darwin_x64 darwin_a64; do
	reject 'overlapping address regions' check -t "$target" "$d/overlap.asm"
	sed 's/0x400000/0x100000000/g' "$d/file_overlap.asm" >"$d/darwin_overlap.asm"
	reject 'overlapping address regions or file-backed placement' check -t "$target" "$d/darwin_overlap.asm"
	cat >"$d/darwin_overlap.asm" <<'EOF'
org 0x100000000
region text
	byte 1
end
emit text
region data, address=0x100000000
	reserve u8[8]
end
EOF
	reject 'overlapping address regions or file-backed placement' check -t "$target" "$d/darwin_overlap.asm"
done
cat >"$d/overflow.asm" <<'EOF'
region storage, address=0xfffffffffffffff0
	reserve u8[32]
end
EOF
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64; do
	reject 'address region layout overflow' check -t "$target" "$d/overflow.asm"
done
cat >"$d/overflow.asm" <<'EOF'
region storage, address=0xfffffffffffffff1
	align 16
end
EOF
reject 'address region layout overflow' check -t sysv_x64 "$d/overflow.asm"
cat >"$d/overflow.asm" <<'EOF'
region storage, address=0xfffffffffffffff1
	reserve u8[1], align=16
end
EOF
reject 'address region layout overflow' check -t sysv_x64 "$d/overflow.asm"
cat >"$d/overflow.asm" <<'EOF'
region storage, address=0xfffffffffffffff0
	reserve u8[16]
end
EOF
reject 'address region layout overflow' check -t sysv_x64 "$d/overflow.asm"
cat >"$d/ordinary.hydro" <<'EOF'
region text
export function main(): i64
	return 0
end
export function __hydro_image(): i64
	return 7
end
end
EOF
for target in sysv_x64 aapcs64; do
	"$sap" build -t "$target" "$d/ordinary.hydro" -o "$d/ordinary-$target"
	chmod +x "$d/ordinary-$target"
done
if [[ $X64_CAN_RUN == 1 ]]; then run_x64 "$d/ordinary-sysv_x64"; fi
if [[ -n $A64_QEMU || $HOST_ARCH == aarch64 ]]; then run_a64 "$d/ordinary-aapcs64"; fi
cat >"$d/recovery.hydro" <<'EOF'
image
	bogus
end
region text
export function main(): i64
	return 0
end
end
EOF
reject 'unknown or duplicate image field' check -t sysv_x64 "$d/recovery.hydro"
if grep -Eq ':[0-9]{3,}:|:0:' "$d/error"; then cat "$d/error"; exit 1; fi
if grep -q 'unresolved image symbol or region' "$d/error"; then cat "$d/error"; exit 1; fi
cat >"$d/recovery.hydro" <<'EOF'
image
	entry = end
end
region text
export function main(): i64
	return 0
end
end
EOF
reject 'expected image symbol or integer alignment' check -t sysv_x64 "$d/recovery.hydro"
if grep -Eq ':[0-9]{3,}:|:0:' "$d/error"; then cat "$d/error"; exit 1; fi
cat >"$d/recovery.hydro" <<'EOF'
image
	bogus
EOF
reject 'unknown or duplicate image field' check -t sysv_x64 "$d/recovery.hydro"
if grep -Eq ':[0-9]{3,}:|:0:' "$d/error"; then cat "$d/error"; exit 1; fi
echo 'PASS: deterministic custom image, explicit baseline, boundaries, BSS, imports, diagnostics and ordinary main'
