#!/usr/bin/env bash
# Focused verification for i386 ELF32 REL object serialization (issue #281).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
if [ ! -x "$SAPPHIRE" ]; then
	echo "SKIP: sapphire not executable at $SAPPHIRE" >&2
	exit 0
fi

TMP="$(mktemp -d /tmp/opencode/test_elf32_obj.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/fixture.asm" <<'EOF'
bits 32
extern ext_call, function
extern ext_data, object

ELF32_MAGIC = 0x12345678
export ELF32_MAGIC
export elf32_add, function
export elf32_weak, function, weak
export elf32_hidden, function, hidden
export data_obj, object

region rodata, alloc, align=16
ro_head: dword 1, 2, 3, 4
ro_mid: dword 5
end

region data, alloc, write, align=8
data_obj: dword 0
data_val: dword 7
data_ref: dword ro_mid
data_slot: dword ext_data
data_fn: dword ext_call
end

region bss, alloc, write, nobits, align=16
bss_slot: fill 32
end

region text, alloc, exec, align=32
elf32_add:
	push ebx
	call elf32_pic_thunk
elf32_pic_base:
	add ebx, gotpc(elf32_pic_base)
	mov eax, dword [ebx + got(ext_data)]
	mov eax, dword [eax]
	lea ecx, [ebx + gotoff(data_val)]
	mov ecx, dword [ecx]
	add eax, ecx
	push eax
	call plt(ext_call)
	add esp, 4
	pop ebx
	ret
elf32_pic_thunk:
	mov ebx, dword [esp]
	ret
second_base:
	mov ebx, gotpc(second_base)
	add ebx, gotpc(second_base)
	mov ecx, [ebx + got(data_val)]
elf32_weak:
	mov eax, 111
	ret
elf32_hidden:
	mov eax, 7
	ret
elf32_abs:
	mov eax, ext_data
	mov ecx, data_ref
	ret
elf32_pc:
	call ext_call
	jmp ext_call
	ret
end
EOF

"$SAPPHIRE" build -t sysv_x86 --emit obj "$TMP/fixture.asm" -o "$TMP/fixture.o"
"$SAPPHIRE" build -t sysv_x86 --emit obj "$TMP/fixture.asm" -o "$TMP/fixture2.o"
cmp "$TMP/fixture.o" "$TMP/fixture2.o"
echo "PASS: ELF32 object serialization is deterministic"

python3 - "$TMP/fixture.o" <<'PY'
import struct
import sys

path = sys.argv[1]
d = open(path, "rb").read()

def check(cond, msg):
    if not cond:
        raise SystemExit("FAIL: " + msg)

check(len(d) >= 52, "file shorter than ELF32 header")
ident = d[:16]
check(ident[:4] == b"\x7fELF", "bad ELF magic")
check(ident[4] == 1, "EI_CLASS is not ELFCLASS32")
check(ident[5] == 1, "EI_DATA is not little-endian")
check(ident[6] == 1, "EI_VERSION is not EV_CURRENT")
check(ident[7:] == b"\0" * 9, "unexpected OSABI/ABI-version/ident padding")

hdr = struct.unpack_from("<HHIIIIIHHHHHH", d, 16)
(e_type, e_machine, e_version, e_entry, e_phoff, e_shoff, e_flags,
 e_ehsize, e_phentsize, e_phnum, e_shentsize, e_shnum, e_shstrndx) = hdr
check(e_type == 1, "e_type is not ET_REL")
check(e_machine == 3, "e_machine is not EM_386")
check(e_version == 1, "e_version is not 1")
check(e_entry == 0 and e_phoff == 0 and e_flags == 0, "unexpected entry/phoff/flags")
check(e_ehsize == 52, "e_ehsize is not 52")
check(e_phentsize == 0 and e_phnum == 0, "unexpected program headers")
check(e_shentsize == 40, "e_shentsize is not 40")
check(e_shoff % 4 == 0, "e_shoff is not 4-byte aligned")
check(e_shnum >= 8 and e_shstrndx < e_shnum, "invalid section count/string index")
check(e_shoff + e_shnum * 40 <= len(d), "section header table out of bounds")

shdrs = []
for i in range(e_shnum):
    sh = struct.unpack_from("<IIIIIIIIII", d, e_shoff + i * 40)
    shdrs.append(sh)
check(shdrs[0] == (0,) * 10, "section 0 is not SHT_NULL")

def sec_tuple(sh):
    return {
        "name_off": sh[0], "type": sh[1], "flags": sh[2], "addr": sh[3],
        "offset": sh[4], "size": sh[5], "link": sh[6], "info": sh[7],
        "align": sh[8], "entsize": sh[9],
    }

shstr = sec_tuple(shdrs[e_shstrndx])
check(shstr["type"] == 3, "shstrtab is not SHT_STRTAB")
shstr_data = d[shstr["offset"]:shstr["offset"] + shstr["size"]]

def cstr(blob, off):
    check(off <= len(blob), "string offset out of bounds")
    end = blob.find(b"\0", off)
    check(end >= 0, "unterminated string")
    return blob[off:end].decode("ascii", "replace")

sections = {}
for idx, sh in enumerate(shdrs):
    s = sec_tuple(sh)
    s["idx"] = idx
    s["name"] = cstr(shstr_data, s["name_off"]) if idx else ""
    sections[s["name"]] = s
    if idx:
        check(s["addr"] == 0, f"{s['name']}: unexpected sh_addr")
        check(s["offset"] <= len(d), f"{s['name']}: offset beyond file")
        if s["type"] != 8:  # SHT_NOBITS has no file payload
            check(s["offset"] + s["size"] <= len(d), f"{s['name']}: payload out of bounds")
        if s["align"]:
            check(s["align"] & (s["align"] - 1) == 0, f"{s['name']}: alignment not power of two")
            check(s["offset"] % s["align"] == 0, f"{s['name']}: offset not aligned")

expected = [".rodata", ".data", ".bss", ".text", ".note.GNU-stack",
            ".symtab", ".strtab", ".rel.data", ".rel.text", ".shstrtab"]
for name in expected:
    check(name in sections, f"missing section {name}")
check(not any(s["type"] == 4 for s in sections.values()), "unexpected SHT_RELA section")

check(sections[".rodata"]["flags"] == 2 and sections[".rodata"]["align"] == 16, "bad .rodata flags/align")
check(sections[".data"]["flags"] == 3 and sections[".data"]["align"] == 8, "bad .data flags/align")
check(sections[".bss"]["type"] == 8 and sections[".bss"]["flags"] == 3 and
      sections[".bss"]["size"] == 32 and sections[".bss"]["align"] == 16, "bad .bss header")
check(sections[".text"]["flags"] == 6 and sections[".text"]["align"] == 32, "bad .text flags/align")

symtab = sections[".symtab"]
strtab = sections[".strtab"]
check(symtab["type"] == 2 and symtab["entsize"] == 16 and symtab["align"] == 4, "bad .symtab header")
check(symtab["link"] == strtab["idx"], ".symtab link does not point to .strtab")
check(symtab["size"] % 16 == 0, "bad .symtab size")
strtab_data = d[strtab["offset"]:strtab["offset"] + strtab["size"]]

syms = []
for i in range(symtab["size"] // 16):
    st_name, st_value, st_size, st_info, st_other, st_shndx = struct.unpack_from(
        "<IIIBBH", d, symtab["offset"] + i * 16)
    syms.append({
        "idx": i, "name": cstr(strtab_data, st_name), "value": st_value,
        "size": st_size, "info": st_info, "bind": st_info >> 4,
        "type": st_info & 0xf, "other": st_other, "shndx": st_shndx,
    })
check(len(syms) > 10, "too few symbols")
check(all(v == 0 for v in syms[0].values() if not isinstance(v, str)) and syms[0]["name"] == "",
      "symbol 0 is not null")
first_global = next(i for i, s in enumerate(syms) if s["bind"] != 0)
check(symtab["info"] == first_global, "symtab sh_info is not first_nonlocal")
check(all(s["bind"] == 0 for s in syms[:first_global]), "global symbol before sh_info")
check(all(s["bind"] != 0 for s in syms[first_global:]), "local symbol after sh_info")

by_name = {}
for s in syms:
    if s["name"]:
        by_name[s["name"]] = s

check(by_name["ELF32_MAGIC"]["bind"] == 1 and by_name["ELF32_MAGIC"]["type"] == 0 and
      by_name["ELF32_MAGIC"]["shndx"] == 0xfff1 and by_name["ELF32_MAGIC"]["value"] == 0x12345678 and
      by_name["ELF32_MAGIC"]["size"] == 0, "bad absolute constant symbol")
check(by_name["data_obj"]["bind"] == 1 and by_name["data_obj"]["type"] == 1 and
      by_name["data_obj"]["shndx"] == sections[".data"]["idx"] and by_name["data_obj"]["value"] == 0 and
      by_name["data_obj"]["size"] == 4, "bad exported object symbol")
check(by_name["elf32_add"]["bind"] == 1 and by_name["elf32_add"]["type"] == 2 and
      by_name["elf32_add"]["shndx"] == sections[".text"]["idx"] and by_name["elf32_add"]["size"] > 0,
      "bad exported function symbol")
check(by_name["elf32_weak"]["bind"] == 2 and by_name["elf32_weak"]["type"] == 2, "bad weak symbol binding")
check(by_name["elf32_hidden"]["bind"] == 1 and by_name["elf32_hidden"]["type"] == 2 and
      by_name["elf32_hidden"]["other"] == 2, "bad hidden symbol visibility")
check(by_name["ext_call"]["shndx"] == 0 and by_name["ext_call"]["type"] == 2 and
      by_name["ext_call"]["bind"] == 1, "bad undefined function symbol")
check(by_name["ext_data"]["shndx"] == 0 and by_name["ext_data"]["type"] == 1 and
      by_name["ext_data"]["bind"] == 1, "bad undefined object symbol")
for nm, sec, val, sz in [("ro_head", ".rodata", 0, 16), ("ro_mid", ".rodata", 16, 4),
                         ("data_val", ".data", 4, 4), ("data_ref", ".data", 8, 4),
                         ("bss_slot", ".bss", 0, 32)]:
    check(by_name[nm]["bind"] == 0 and by_name[nm]["shndx"] == sections[sec]["idx"] and
          by_name[nm]["value"] == val and by_name[nm]["size"] == sz, f"bad local symbol {nm}")

section_sym_by_shndx = {}
for s in syms:
    if s["type"] == 3 and s["bind"] == 0 and s["name"] == "" and s["value"] == 0 and s["size"] == 0:
        section_sym_by_shndx[s["shndx"]] = s
for sec in (".rodata", ".data", ".bss", ".text"):
    check(sections[sec]["idx"] in section_sym_by_shndx, f"missing section symbol for {sec}")

def parse_rel(sec_name, target_name):
    rs = sections[sec_name]
    ts = sections[target_name]
    check(rs["type"] == 9 and rs["entsize"] == 8 and rs["align"] == 4, f"bad {sec_name} header")
    check(rs["link"] == symtab["idx"], f"{sec_name} does not link symtab")
    check(rs["info"] == ts["idx"], f"{sec_name} sh_info does not name {target_name}")
    check(rs["flags"] & 0x40, f"{sec_name} missing SHF_INFO_LINK")
    check(rs["size"] % 8 == 0, f"bad {sec_name} size")
    tdata = d[ts["offset"]:ts["offset"] + ts["size"]]
    out = []
    for i in range(rs["size"] // 8):
        r_off, r_info = struct.unpack_from("<II", d, rs["offset"] + i * 8)
        typ = r_info & 0xff
        symidx = r_info >> 8
        check(symidx < len(syms), f"{sec_name}[{i}]: symbol index out of range")
        check(r_off + 4 <= len(tdata), f"{sec_name}[{i}]: target offset out of bounds")
        field = struct.unpack_from("<I", tdata, r_off)[0]
        out.append((r_off, typ, symidx, syms[symidx], field))
    return out

data_relocs = parse_rel(".rel.data", ".data")
text_relocs = parse_rel(".rel.text", ".text")

data_by_off = {r[0]: r for r in data_relocs}
check(set(data_by_off) == {8, 12, 16}, "unexpected .rel.data offsets")
r = data_by_off[8]
check(r[1] == 1 and r[3]["type"] == 3 and r[3]["shndx"] == sections[".rodata"]["idx"] and
      r[4] == 16, ".rel.data cross-section R_386_32 addend was not applied in place")
check(data_by_off[12][1] == 1 and data_by_off[12][3]["name"] == "ext_data" and data_by_off[12][4] == 0,
      "bad .rel.data ext_data R_386_32")
check(data_by_off[16][1] == 1 and data_by_off[16][3]["name"] == "ext_call" and data_by_off[16][4] == 0,
      "bad .rel.data boundary R_386_32")
check(16 == sections[".data"]["size"] - 4, "boundary relocation is not the final dword")

types = {r[1] for r in text_relocs}
check({1, 2, 3, 4, 9, 10}.issubset(types), "missing one of the six i386 relocation types in .rel.text")

def has_rel(relocs, typ, pred, field_val=None):
    for r in relocs:
        if r[1] == typ and pred(r) and (field_val is None or r[4] == field_val):
            return True
    return False

check(has_rel(data_relocs, 1, lambda r: r[3]["type"] == 3 and r[3]["shndx"] == sections[".rodata"]["idx"], 16),
      "cross-section REL addend 16 not present in .data bytes")
check(has_rel(text_relocs, 1, lambda r: r[3]["type"] == 3 and r[3]["shndx"] == sections[".data"]["idx"], 8),
      "cross-section REL addend 8 not present in .text bytes")
check(has_rel(text_relocs, 1, lambda r: r[3]["name"] == "ext_data", 0), "missing text R_386_32 to ext_data")
check(has_rel(text_relocs, 2, lambda r: r[3]["name"] == "ext_call", 0xfffffffc), "missing PC32 -4 addend")
check(has_rel(text_relocs, 4, lambda r: r[3]["name"] == "ext_call", 0xfffffffc), "missing PLT32 -4 addend")
check(has_rel(text_relocs, 3, lambda r: r[3]["name"] == "ext_data", 0), "missing GOT32 relocation")
check(has_rel(text_relocs, 9, lambda r: r[3]["type"] == 3 and r[3]["shndx"] == sections[".data"]["idx"], 4),
      "missing GOTOFF relocation/addend 4")
check(has_rel(text_relocs, 10, lambda r: r[3]["type"] == 3 and r[3]["shndx"] == sections[".text"]["idx"], 2),
      "missing GOTPC relocation/addend 2")
check([r[4] for r in text_relocs if r[1] == 10] == [2, 1, 7], "GOTPC must use P minus the saved PC")
check(has_rel(text_relocs, 3, lambda r: r[3]["name"] == "data_val", 0), "GOT32 lost local symbol identity")

print("PASS: ELF32 header, sections, symbols, REL addends, bounds, alignment, and cross-section relocations")
PY

# ELF64 writer output must remain byte-identical to the golden bootstrap baseline.
cat > "$TMP/elf64_guard.asm" <<'EOF'
bits 64
extern ext_fn, function
extern ext_data, object
MAGIC_CONST = 0x1234
export MAGIC_CONST
export demo_add, function
export counter, object
region rodata, alloc, align=16
table:
	qword 1, 2, 3
end
region data, alloc, write, align=8
counter:
	qword 7
ptr:
	qword counter
end
region bss, alloc, write, nobits, align=16
buf:
	reserve u64[4]
end
region text, alloc, exec, align=16
demo_add:
	do
		let t0 @ abi.t0, r @ abi.ret0
		addr @t0, ext_data
		t0 = mem64[t0]
		addr @r, counter
		r = mem64[r]
		r += t0
		invoke ext_fn
		ret
	end
end
EOF
"$SAPPHIRE" build -t sysv_x64 --emit obj "$TMP/elf64_guard.asm" -o "$TMP/elf64_guard.o"
python3 - "$TMP/elf64_guard.o" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read()
assert d[:4] == b"\x7fELF" and d[4] == 2 and d[5] == 1, "ELF64 header changed"
e_type, e_machine, e_version, e_entry, e_phoff, e_shoff, e_flags, e_ehsize, e_phentsize, e_phnum, e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHIQQQIHHHHHH", d, 16)
assert (e_type, e_machine, e_ehsize, e_shentsize) == (1, 62, 64, 64), "ELF64 header fields changed"
assert e_shoff % 8 == 0
shdrs = [struct.unpack_from("<IIQQQQIIQQ", d, e_shoff + i * 64) for i in range(e_shnum)]
assert all(sh[1] != 9 for sh in shdrs), "ELF64 unexpectedly emitted SHT_REL"
sym = [sh for sh in shdrs if sh[1] == 2]
assert len(sym) == 1 and sym[0][9] == 24 and sym[0][8] == 8, "ELF64 symtab layout changed"
print("PASS: ELF64 object header, RELA, and symbol table layout preserved")
PY
if [ -x ./bootstrap/sapphire-sysv_x64 ]; then
	./bootstrap/sapphire-sysv_x64 build -t sysv_x64 --emit obj "$TMP/elf64_guard.asm" -o "$TMP/elf64_ref.o"
	cmp "$TMP/elf64_guard.o" "$TMP/elf64_ref.o"
	echo "PASS: ELF64 object bytes match golden baseline"
fi

# Optional real i386 link/load check (skipped when 32-bit multilib is absent).
cat > "$TMP/link.asm" <<'EOF'
bits 32
extern ext_call, function
extern ext_data, object
export probe, function
region text, alloc, exec, align=16
	fill 19, 0x90
probe:
	push ebx
	call pic_thunk
pic_base:
	nop
	add ebx, gotpc(pic_base)
	mov eax, dword [ebx + got(ext_data)]
	mov eax, dword [eax]
	mov ecx, [ebx + got(local_val)]
	mov ecx, dword [ecx]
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
region data, alloc, write, align=8
	dword 99
local_val: dword 7
end
EOF
cat > "$TMP/provider.c" <<'EOF'
int ext_data = 35;
int ext_call(int x) { return x; }
EOF
cat > "$TMP/check.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>
int main(void) {
    void *h = dlopen("./libprobe.so", RTLD_NOW | RTLD_LOCAL);
    if (!h) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    int (*fn)(void) = (int (*)(void))dlsym(h, "probe");
    if (!fn) return 2;
    return fn() == 42 ? 0 : 3;
}
EOF
if printf 'int main(void){return 0;}\n' > "$TMP/probe.c" && cc -m32 "$TMP/probe.c" -o "$TMP/probe32" >/dev/null 2>&1; then
	"$SAPPHIRE" build -t sysv_x86 --emit obj "$TMP/link.asm" -o "$TMP/link.o"
	cc -m32 -fPIC -shared "$TMP/provider.c" -Wl,-soname,libprovider.so -o "$TMP/libprovider.so"
	cc -m32 -shared -nostdlib "$TMP/link.o" -L"$TMP" -lprovider -Wl,-z,text \
		-Wl,-rpath,'$ORIGIN' -o "$TMP/libprobe.so"
	cc -m32 "$TMP/check.c" -ldl -o "$TMP/check"
	(cd "$TMP" && LD_LIBRARY_PATH="$TMP" ./check)
	echo "PASS: ELF32 object linked by GNU ld and loaded at runtime"
else
	echo "SKIP: 32-bit multilib compiler not available for link/runtime test"
fi
