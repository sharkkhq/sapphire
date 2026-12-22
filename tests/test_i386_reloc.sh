#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
SAP="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/sapphire-i386-reloc.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cat >"$TMP/reloc.asm" <<'EOF'
bits 32
extern ext_data
extern ext_call
extern iat_ext

export probe, function
region text, alloc, exec, align=16
probe:
	push ebx
	call pic_thunk
pic_base:
	add ebx, gotpc(pic_base)
	mov eax, dword [ebx + got(ext_data)]
	mov eax, dword [eax]
	mov ecx, dword [ebx + gotoff(local_data + 4)]
	add eax, ecx
	sub esp, 4
	push eax
	call plt(ext_call)
	add esp, 8
	pop ebx
	ret
pic_thunk:
	mov ebx, dword [esp]
	ret
end

region data, alloc, write
local_data: dword 0, 7
end
EOF

"$SAP" build -t sysv_x86 --emit obj "$TMP/reloc.asm" -o "$TMP/reloc.o"
readelf -h "$TMP/reloc.o" | grep -q 'Machine:.*Intel 80386'
RELOCS="$(readelf -rW "$TMP/reloc.o")"
for typ in R_386_PLT32 R_386_GOT32 R_386_GOTPC R_386_GOTOFF; do
	grep -q "$typ" <<<"$RELOCS"
done
DISASM="$(objdump -dr "$TMP/reloc.o")"
grep -q $'add    \\$0x2,%ebx' <<<"$DISASM"
grep -q $'mov    0x4(%ebx),%ecx' <<<"$DISASM"
grep -q 'R_386_PLT32.*ext_call' <<<"$DISASM"

# The private helper is explicitly internal and returns EBX. The C entry
# points must preserve incoming EBX, including the call-to-next/pop PIC idiom
# (#281, #288).
pic=tests/fixtures/i386/pic.asm
check_pic() {
	"$SAP" check --contracts --emit obj -t sysv_x86 "$1" >"$TMP/proof"
	grep -q '3 proven, 0 violated, 0 unproven' "$TMP/proof"
}
check_pic "$pic"
"$SAP" export -t sysv_x86 "$pic::probe,probe_inline" --emit-asm "$TMP/wrapper.asm" -o "$TMP/private.o"
check_pic "$TMP/wrapper.asm"
sed 's/push ebx/sub esp, 4/; s/pop ebx/add esp, 4/' "$pic" >"$TMP/leak.asm"
if "$SAP" check --contracts --emit obj -t sysv_x86 "$TMP/leak.asm" >"$TMP/leak.log" 2>&1; then
	echo 'FAIL: missing EBX restore at C boundary went undetected' >&2
	exit 1
fi
grep -q 'callee-saved GP register is not preserved' "$TMP/leak.log"

cat >"$TMP/provider.c" <<'EOF'
int ext_data = 35;
int ext_call(int x) { return x; }
int ext_pc(void) { return 0; }
EOF
if printf '#include <dlfcn.h>\nint main(void){return 0;}\n' | cc -m32 -x c - -ldl -o "$TMP/c32" 2>/dev/null && "$TMP/c32"; then
cc -m32 -fPIC -shared "$TMP/provider.c" -Wl,-soname,libprovider.so -o "$TMP/libprovider.so"
cc -m32 -shared -nostdlib "$TMP/reloc.o" -L"$TMP" -lprovider -Wl,-z,text -Wl,-rpath,'$ORIGIN' -o "$TMP/libprobe.so"

cat >"$TMP/check.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char **argv) {
    void *h = dlopen("./libprobe.so", RTLD_NOW | RTLD_LOCAL);
    if (!h) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    int (*probe)(void) = (int (*)(void))dlsym(h, "probe");
    int (*probe_inline)(void) = (int (*)(void))dlsym(h, "probe_inline");
    if (!probe) return 2;
    if (probe() != 42) return 3;
    if (argc > 1 && (!probe_inline || probe_inline() != 42)) return 4;
    return 0;
}
EOF
cc -m32 "$TMP/check.c" -ldl -o "$TMP/check"
(cd "$TMP" && LD_LIBRARY_PATH="$TMP" ./check)
cc -m32 -shared -nostdlib "$TMP/private.o" -Wl,-z,text,-z,defs -o "$TMP/libprobe.so"
(cd "$TMP" && ./check inline)
else
	echo 'SKIP: PIC execution requires runnable 32-bit C host'
fi

cat >"$TMP/all_forms.asm" <<'EOF'
bits 32
extern ext_data
extern iat_ext
extern ext_call
region text, exec
entry:
	mov eax, ext_data
	mov eax, dword [ext_data]
	mov eax, dword [ebp + ext_data]
	call dword [iat_ext]
	push ext_data
	call ext_call
	jmp ext_call
	jne ext_call
	call plt(ext_call)
	lea eax, [eax + got(ext_data)]
	mov ebx, gotpc(entry)
	lea eax, [esi + gotoff(ext_data)]
end
EOF
"$SAP" build -t sysv_x86 --emit obj "$TMP/all_forms.asm" -o "$TMP/all_forms.o"
FORMS_RELOCS="$(readelf -rW "$TMP/all_forms.o")"
grep -q 'R_386_32' <<<"$FORMS_RELOCS"
grep -q 'R_386_PC32' <<<"$FORMS_RELOCS"

cat >"$TMP/addends.asm" <<'EOF'
bits 32
extern ext_data
extern ext_call
region text, exec
entry:
	mov eax, ext_data + 4
	push ext_data + 4
	mov eax, dword [ext_data + 4]
	mov dword [ext_data + 8], eax
	mov ax, word [ext_data + 12]
	mov ebx, dword [ext_data + 16]
	call ext_call + 4
	call plt(ext_call + 4)
	mov eax, dword [ebx + got(ext_data + 4)]
	lea eax, [esi + gotoff(ext_data + 4)]
end
EOF
"$SAP" build -t sysv_x86 --emit obj "$TMP/addends.asm" -o "$TMP/addends.o"
ADDEND_RELOCS="$(readelf -rW "$TMP/addends.o")"
ADDEND_DIS="$(objdump -dr "$TMP/addends.o")"
for expect in \
	'^00000001 .*R_386_32 .*ext_data' \
	'^00000006 .*R_386_32 .*ext_data' \
	'^0000000b .*R_386_32 .*ext_data' \
	'^00000010 .*R_386_32 .*ext_data' \
	'^00000016 .*R_386_32 .*ext_data' \
	'^0000001c .*R_386_32 .*ext_data' \
	'^00000021 .*R_386_PC32 .*ext_call' \
	'^00000026 .*R_386_PLT32 .*ext_call' \
	'^0000002c .*R_386_GOT32 .*ext_data' \
	'^00000032 .*R_386_GOTOFF .*ext_data'; do
	grep -Eq "$expect" <<<"$ADDEND_RELOCS"
done
for bytes in 'b8 04 00 00 00' '68 04 00 00 00' 'a1 04 00 00 00' 'a3 08 00 00 00' '66 a1 0c 00 00 00' '8b 1d 10 00 00 00' '8b 83 04 00 00 00' '8d 86 04 00 00 00'; do
	grep -q "$bytes" <<<"$ADDEND_DIS"
done

check_reject() {
	local body="$1" diag="${2:-}"
	cat >"$TMP/bad.asm" <<EOF
bits 32
extern ext_data
region text, exec
entry:
	$body
end
EOF
	if "$SAP" build -t sysv_x86 --emit obj "$TMP/bad.asm" -o "$TMP/bad.o" >"$TMP/bad.out" 2>"$TMP/bad.err"; then
		echo "unexpected success: $body" >&2
		exit 1
	fi
	if [ -n "$diag" ] && ! grep -q "$diag" "$TMP/bad.err"; then
		echo "missing diagnostic ($diag): $body" >&2
		cat "$TMP/bad.err" >&2
		exit 1
	fi
}

check_reject 'mov ax, ext_data'
check_reject 'mov eax, gotpcrel(ext_data)'
check_reject 'mov eax, tpoff(ext_data)'
check_reject 'mov ax, gotpc(ext_data)'
check_reject 'mov r8d, gotpc(entry)' 'unknown or unsupported x86 instruction/operand form'
check_reject 'mov ebx, gotpc(ext_data)' 'same section'
check_reject 'push got(ext_data)'
check_reject 'call gotpc(ext_data)'
check_reject 'lea eax, [eax + ecx + got(ext_data)]'
check_reject 'lea eax, [ebx + gotpc(ext_data)]'
check_reject 'lea eax, [rel ext_data]'
check_reject 'mov eax, lo12(ext_data)'
for body in 'add eax, ext_data' 'cmp eax, ext_data' 'test eax, ext_data' \
	'imul eax, eax, ext_data' 'shld eax, ebx, ext_data' 'shl eax, ext_data' \
	'mov dword [ext_data], ext_data' 'add eax, $'; do
	check_reject "$body" 'unknown or unsupported x86 instruction/operand form'
done

echo 'PASS: i386 relocations'
