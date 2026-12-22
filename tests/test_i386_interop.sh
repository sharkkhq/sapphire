#!/usr/bin/env bash
# Cross-link on every host with LLVM. Exercise both OS loaders when available.
set -euo pipefail
cd "$(dirname "$0")/.."
sap=${SAPPHIRE:-$PWD/sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/api.asm" <<'ASM'
contract example
	stack_args 8
	outputs eax
	stack_max 0
	stack_net 0
end
if_abi win32_x86
	contract small_value
		stack_args 8
		outputs eax, edx
		clobbers ecx
		stack_net 0
	end
else
	contract small_value
		stack_args 12
		outputs eax
		clobbers ecx, edx
		stack_net -4
	end
end
contract large_value
	stack_args 12
	outputs eax
	clobbers ecx, edx
	stack_net -abi.SRET_POP
end
region text
example:
	mov eax, [esp + 8]
	mov eax, [eax]
	ret
small_value:
	if_abi windows
		mov ecx, [esp + 8]
		mov eax, [ecx]
		mov edx, [ecx + 4]
		ret
	else
		mov eax, [esp + 4]
		mov ecx, [esp + 12]
		mov edx, [ecx]
		mov [eax], edx
		mov edx, [ecx + 4]
		mov [eax + 4], edx
		ret 4
	end
large_value:
	mov eax, [esp + 4]
	mov ecx, [esp + 12]
	mov edx, [ecx]
	mov [eax], edx
	mov edx, [ecx + 4]
	mov [eax + 4], edx
	mov edx, [ecx + 8]
	mov [eax + 8], edx
	mov edx, [ecx + 12]
	mov [eax + 12], edx
	if_abi windows
		ret
	else
		ret 4
	end
end
ASM
spec="$tmp/api.asm::example,small_value,large_value"
for target in sysv_x86 win32_x86; do
	"$sap" check -t "$target" --contracts --check-unemitted "$tmp/api.asm"
done
"$sap" export -t sysv_x86 "$spec" -o "$tmp/api.o"
"$sap" export -t win32_x86 "$spec" --def "$tmp/api.def" -o "$tmp/api.obj"
"$sap" export -t win32_x86 "$spec" --dllexport -o "$tmp/direct.obj"

cat > "$tmp/imports.asm" <<'ASM'
dll_import kernel, "KERNEL32.dll"
	Sleep, stdcall 4
	GetCurrentProcessId, stdcall 0
end
contract identify
	stack_args 0
	outputs eax
	clobbers abi.volatile_gp, flags
	stack_max 8
	stack_net 0
end
region text, exec
identify:
	push 0
	call [iat_Sleep]
	call [iat_GetCurrentProcessId]
	ret
end
ASM
"$sap" check -t win32_x86 --contracts "$tmp/imports.asm"
"$sap" export -t win32_x86 --dllexport "$tmp/imports.asm::identify" -o "$tmp/imports.obj"

cat > "$tmp/load.c" <<'C'
#ifdef _WIN32
__declspec(dllimport) void *__stdcall LoadLibraryA(const char *);
__declspec(dllimport) void *__stdcall GetProcAddress(void *, const char *);
__declspec(dllimport) void __stdcall ExitProcess(unsigned);
__declspec(dllimport) unsigned __stdcall GetCurrentProcessId(void);
#define OPEN(path) LoadLibraryA(path)
#define FIND GetProcAddress
#else
#include <dlfcn.h>
#define OPEN(path) dlopen(path, RTLD_NOW)
#define FIND dlsym
#endif
typedef struct { unsigned a, b; } Small;
typedef struct { unsigned a, b, c, d; } Large;
_Static_assert(sizeof(void *) == 4 && sizeof(Small) == 8 && sizeof(Large) == 16, "i386 layout");
static int test(const char *path) {
    void *h = OPEN(path);
    if (!h) return 1;
    char *(*example)(int,char **) = FIND(h,"example");
    Small (*small)(unsigned,Small *) = FIND(h,"small_value");
    Large (*large)(unsigned,Large *) = FIND(h,"large_value");
    if (!example || !small || !large || FIND(h,"_example")) return 2;
    char *text = "Sapphire";
    for (unsigned i = 0; i < 10000; i++) {
        Small a = {i,~i}; Large b = {i,2,3,~i};
        if (example(1,&text) != text) return 3;
        Small s = small(1,&a);
        if (s.a != i || s.b != ~i) return 4;
        Large l = large(1,&b);
        if (l.a != i || l.b != 2 || l.c != 3 || l.d != ~i) return 5;
    }
    return 0;
}
#ifdef _WIN32
void start(void) {
    void *kernel = OPEN("imports.dll");
    if (!kernel) ExitProcess(6);
    unsigned (*identify)(void) = FIND(kernel, "identify");
    if (!identify || identify() != GetCurrentProcessId()) ExitProcess(7);
    ExitProcess(test("api.dll"));
}
#else
int main(void) { return test("./api.so"); }
#endif
C
cd "$tmp"
if printf '#include <dlfcn.h>\nint main(void){return 0;}\n' | gcc -m32 -x c - -ldl -o probe 2>/dev/null && ./probe; then
	gcc -m32 -shared -Wl,-z,text api.o -o api.so
	gcc -m32 -O2 load.c -ldl -o load
	./load
	echo 'PASS: i386 dlopen and 10,000 string, 8-byte and 16-byte returns'
elif [[ ${CI_GROUP:-} == core ]]; then
	echo 'FAIL: the core CI job requires a runnable gcc -m32 loader' >&2
	exit 1
else
	echo 'SKIP: no runnable gcc -m32 host'
fi
if ! command -v lld-link >/dev/null; then
	echo 'SKIP: lld-link unavailable'
	exit 0
fi
lld-link /dll /machine:x86 /noentry /out:direct.dll direct.obj
lld-link /dll /machine:x86 /noentry /out:definition.dll /def:api.def api.obj
if ld -V 2>&1 | grep -qw i386pe; then
	ld -mi386pe --dll -e 0 --exclude-all-symbols -o gnu.dll api.obj api.def
fi
if command -v i686-w64-mingw32-gcc >/dev/null; then
	i686-w64-mingw32-gcc -shared -o mingw.dll api.obj api.def
fi
echo 'PASS: i386 DLL link with directives and plain .def names'
if ! command -v llvm-dlltool >/dev/null || ! command -v clang >/dev/null; then
	echo 'SKIP: Win32 loader build needs llvm-dlltool and clang'
	exit 0
fi
printf 'LIBRARY KERNEL32.dll\nEXPORTS\nLoadLibraryA@4\nGetProcAddress@8\nExitProcess@4\nSleep@4\nGetCurrentProcessId@0\n' > kernel32.def
llvm-dlltool -k -m i386 -d kernel32.def -l kernel32.lib
lld-link /dll /machine:x86 /noentry /out:imports.dll imports.obj kernel32.lib
clang --target=i686-pc-windows-msvc -ffreestanding -O2 -c load.c -o load.obj
lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 /out:load.exe load.obj kernel32.lib
if [[ -n ${SAPPHIRE_WINDOWS_STAGE:-} ]]; then
	mkdir -p "$SAPPHIRE_WINDOWS_STAGE/i386"
	cp load.exe *.dll "$SAPPHIRE_WINDOWS_STAGE/i386/"
fi
if [[ ${SAPPHIRE_TEST_WINE:-0} == 1 ]]; then
	export WINEPREFIX="$tmp/wine" WINEDEBUG=-all WINEDLLOVERRIDES='mscoree,mshtml='
	for dll in *.dll; do
		[[ $dll == imports.dll ]] && continue
		cp "$dll" api.dll
		wine ./load.exe
		echo "PASS: Win32 LoadLibraryA, GetProcAddress and 10,000 calls per shape ($dll)"
	done
	wineserver -w
else
	echo 'SKIP: set SAPPHIRE_TEST_WINE=1 to execute the Win32 loader under Wine'
fi
