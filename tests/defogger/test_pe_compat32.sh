#!/usr/bin/env bash
# tests/defogger/test_pe_compat32.sh — Issue #222/#223 tests:
#   PE32/PE32+ module loader/exports/imports/symbols, offline x/disas,
#   MSVC demangling, 32-bit compat unpack/repack, live compat32 regs/disas/args,
#   attach-by-name/launch ergonomics, Yama diagnostics, and regression smoke tests.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_pe.XXXXXX)"
BG_PIDS=()

cleanup() {
    for p in "${BG_PIDS[@]:-}"; do
        if [[ -n "${p}" ]] && kill -0 "${p}" 2>/dev/null; then
            kill -9 "${p}" 2>/dev/null || true
            wait "${p}" 2>/dev/null || true
        fi
    done
    rm -rf "${TMP}"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

assert_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if ! grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (expected '${needle}')"
    fi
}

assert_not_contains() {
    local haystack="$1" needle="$2" msg="$3"
    if grep -Fq -- "${needle}" <<< "${haystack}"; then
        echo "--- output ---" >&2
        echo "${haystack}" >&2
        echo "--------------" >&2
        fail "${msg} (unexpected '${needle}')"
    fi
}

[[ -x "${SAPPHIRE}" ]] || fail "sapphire not found at ${SAPPHIRE}"
if [[ ! -x "${DEFOGGER}" ]]; then
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${TMP}/defogger"
    chmod +x "${TMP}/defogger"
    DEFOGGER="${TMP}/defogger"
fi

echo "== 1. Synthesize valid PE32 and PE32+ binaries (3 sections, 320 exports, forwarded + mangled, imports) =="
python3 - "${TMP}" <<'PY'
import struct, sys

def build(path, pe64, code_bytes):
    is64 = pe64
    machine = 0x8664 if is64 else 0x14c
    magic = 0x20b if is64 else 0x10b
    image_base = 0x140000000 if is64 else 0x400000
    opt_size = 240 if is64 else 224
    sections = [
        (b'.text\x00\x00\x00', 0x1000, 0x1000, 0x1000, 0x400),
        (b'.rdata\x00\x00', 0x2000, 0x2000, 0x2000, 0x1400),
        (b'.data\x00\x00\x00', 0x4000, 0x1000, 0x1000, 0x3400),
    ]
    num_exports = 320
    file_size = 0x400 + 0x1000 + 0x2000 + 0x1000
    buf = bytearray(file_size)
    buf[0:2] = b'MZ'
    e_lfanew = 0x80
    struct.pack_into('<I', buf, 0x3c, e_lfanew)
    buf[e_lfanew:e_lfanew+4] = b'PE\0\0'
    coff = e_lfanew + 4
    struct.pack_into('<HHIIIHH', buf, coff, machine, len(sections), 0, 0, 0, opt_size, 0x102)
    opt = coff + 20
    struct.pack_into('<H', buf, opt, magic)
    struct.pack_into('<I', buf, opt+4, 0x1000)
    struct.pack_into('<I', buf, opt+16, 0x1000)
    if is64:
        struct.pack_into('<Q', buf, opt+24, image_base)
    else:
        struct.pack_into('<I', buf, opt+28, image_base)
    struct.pack_into('<II', buf, opt+32, 0x1000, 0x200)
    struct.pack_into('<I', buf, opt+56, 0x5000)
    struct.pack_into('<I', buf, opt+60, 0x400)
    ddir = opt + (112 if is64 else 96)
    nrva = opt + (108 if is64 else 92)
    struct.pack_into('<I', buf, nrva, 16)
    struct.pack_into('<II', buf, ddir + 0*8, 0x2000, 0x2000)
    struct.pack_into('<II', buf, ddir + 1*8, 0x4000, 0x200)
    struct.pack_into('<II', buf, ddir + 5*8, 0x4800, 0x40)
    struct.pack_into('<II', buf, ddir + 9*8, 0x4900, 0x40)
    sec_off = opt + opt_size
    for i, (name, va, vs, rawsz, rawptr) in enumerate(sections):
        off = sec_off + i*40
        buf[off:off+8] = name
        struct.pack_into('<IIII', buf, off+8, vs, va, rawsz, rawptr)
        struct.pack_into('<I', buf, off+36, 0x60000020 if i == 0 else 0x40000040)
    def rva2off(rva):
        for name, va, vs, rawsz, rawptr in sections:
            if va <= rva < va + rawsz:
                return rawptr + (rva - va)
        raise ValueError(hex(rva))
    exp_base = rva2off(0x2000)
    dll_name_rva = 0x2300
    funcs_rva = 0x2040
    names_rva = funcs_rva + 4*num_exports
    ords_rva = names_rva + 4*num_exports
    str_rva = ((ords_rva + 2*num_exports + 15) & ~15)
    assert str_rva + 0x800 < 0x3f00
    dn = b'synthetic.dll\x00'
    buf[rva2off(dll_name_rva):rva2off(dll_name_rva)+len(dn)] = dn
    buf[rva2off(0x3f00):rva2off(0x3f00)+len(b'KERNEL32.Sleep\x00')] = b'KERNEL32.Sleep\x00'
    buf[rva2off(0x3f40):rva2off(0x3f40)+len(b'USER32.MessageBoxA\x00')] = b'USER32.MessageBoxA\x00'
    nfunc = num_exports
    nnames = num_exports - 4
    forward = {0: 0x3f00, 1: 0x3f40}
    for i in range(nfunc):
        frva = forward.get(i, 0x1000 + i*4)
        struct.pack_into('<I', buf, rva2off(funcs_rva + i*4), frva)
    cur = str_rva
    for j in range(nnames):
        idx = j if j < 2 else j + 2
        nm = b'?MangledMethod@MyClass@@QEAAHXXZ\x00' if j == 2 else f'Export{j:04d}\x00'.encode()
        struct.pack_into('<I', buf, rva2off(names_rva + j*4), cur)
        struct.pack_into('<H', buf, rva2off(ords_rva + j*2), idx)
        buf[rva2off(cur):rva2off(cur)+len(nm)] = nm
        cur += len(nm)
        assert cur < 0x3ee0
    struct.pack_into('<IIHHIIIIIII', buf, exp_base, 0, 0, 0, 0, dll_name_rva, 1, nfunc, nnames,
                     funcs_rva, names_rva, ords_rva)
    imp_base = rva2off(0x4000)
    thunk_sz = 8 if is64 else 4
    ilt_rva, iat_rva, dll_rva, ibn_rva = 0x4100, 0x4200, 0x4300, 0x4400
    struct.pack_into('<IIIII', buf, imp_base, ilt_rva, 0, 0, dll_rva, iat_rva)
    dll = b'kernel32.dll\x00'
    buf[rva2off(dll_rva):rva2off(dll_rva)+len(dll)] = dll
    def put_ibn(rva, hint, s):
        off = rva2off(rva)
        struct.pack_into('<H', buf, off, hint)
        b = s.encode() + b'\x00'
        buf[off+2:off+2+len(b)] = b
        return len(b) + 2
    l1 = put_ibn(ibn_rva, 7, 'CreateFileW')
    l2 = put_ibn(ibn_rva + l1, 9, 'GetProcAddress')
    vals = [ibn_rva, ibn_rva + l1, (0x80000000 if not is64 else 0x8000000000000000) | 5]
    for i, v in enumerate(vals):
        fmt = '<Q' if is64 else '<I'
        struct.pack_into(fmt, buf, rva2off(ilt_rva + i*thunk_sz), v)
        struct.pack_into(fmt, buf, rva2off(iat_rva + i*thunk_sz), v)
    buf[0x400:0x400+len(code_bytes)] = code_bytes
    open(path, 'wb').write(buf)

build(sys.argv[1] + '/test32.dll', False, bytes.fromhex('55 8b ec ff 50 04 c2 08 00'))
build(sys.argv[1] + '/test64.dll', True,  bytes.fromhex('55 48 89 e5 ff 51 10 c3'))
PY
[[ -s "${TMP}/test32.dll" && -s "${TMP}/test64.dll" ]] || fail "PE synthesis failed"
echo "PASS: PE32/PE32+ fixtures generated"

echo "== 2. PE32 offline: pe load, modules, exports, imports, sym, x, disas, abi, info, demangle =="
OUT32="$("${DEFOGGER}" \
    -e "pe load ${TMP}/test32.dll" \
    -e "modules" \
    -e "exports test32.dll Export0003" \
    -e "exports test32.dll Export0000" \
    -e "exports test32.dll Export0001" \
    -e "exports test32.dll Mangled" \
    -e "imports test32.dll" \
    -e "sym @test32.dll+0x1000" \
    -e "sym @test32.dll!Export0003" \
    -e "sym test32.dll!Export0003" \
    -e "x/9bx @test32.dll+0x1000" \
    -e "disas @test32.dll+0x1000 7" \
    -e "abi" \
    -e "pe info test32.dll" \
    -e "pe demangle ?foo@Bar@@QEAAHXXZ")"
assert_contains "${OUT32}" "loaded: base=0x0000000000400000" "PE32 load base"
assert_contains "${OUT32}" "kind=PE32" "PE32 kind"
assert_contains "${OUT32}" "exports=320" "PE32 export count"
assert_contains "${OUT32}" "imports=3" "PE32 import count"
assert_contains "${OUT32}" "path=${TMP}/test32.dll" "PE32 path"
assert_contains "${OUT32}" "rva=0x00001014 va=0x0000000000401014 ord=6 name=Export0003" "PE32 export entry"
assert_contains "${OUT32}" "fwd=KERNEL32.Sleep" "PE32 forwarded export 1"
assert_contains "${OUT32}" "fwd=USER32.MessageBoxA" "PE32 forwarded export 2"
assert_contains "${OUT32}" "?MangledMethod@MyClass@@QEAAHXXZ" "PE32 raw MSVC mangled name"
assert_contains "${OUT32}" "MyClass::MangledMethod" "PE32 demangled export name"
assert_contains "${OUT32}" "iat=0x0000000000404200 kernel32.dll!CreateFileW" "PE32 import by name 1"
assert_contains "${OUT32}" "iat=0x0000000000404204 kernel32.dll!GetProcAddress" "PE32 import by name 2"
assert_contains "${OUT32}" "iat=0x0000000000404208 kernel32.dll!#5" "PE32 import by ordinal"
assert_contains "${OUT32}" "0x0000000000401000 @test32.dll+0x1000" "PE32 @module+offset symbol"
assert_contains "${OUT32}" "0x0000000000401014 @test32.dll!Export0003" "PE32 @module!export symbol"
assert_contains "${OUT32}" "0x0000000000401014 test32.dll!Export0003" "PE32 module!export symbol"
assert_contains "${OUT32}" "0x0000000000401000: 55 8b ec ff 50 04 c2 08 00" "PE32 offline x/ bytes"
assert_contains "${OUT32}" "call dword [eax + 0x4]" "PE32 32-bit disas decode"
assert_contains "${OUT32}" "indirect/vtable call (thiscall: this=ecx)" "PE32 thiscall vtable hint"
assert_contains "${OUT32}" "thiscall ret 0x00000008: callee pops 8 bytes (esp += 0x0000000c)" "PE32 ret N cleanup hint"
assert_contains "${OUT32}" "abi: thiscall" "PE32 auto ABI thiscall"
assert_contains "${OUT32}" "sections=3" "PE32 info sections"
assert_contains "${OUT32}" ".text" ".text section"
assert_contains "${OUT32}" ".rdata" ".rdata section"
assert_contains "${OUT32}" ".data" ".data section"
assert_contains "${OUT32}" "export=0x00002000/0x00002000" "PE32 export dir parsed"
assert_contains "${OUT32}" "import=0x00004000/0x00000200" "PE32 import dir parsed"
assert_contains "${OUT32}" "basereloc=0x00004800/0x00000040" "PE32 basereloc dir parsed"
assert_contains "${OUT32}" "tls=0x00004900/0x00000040" "PE32 tls dir parsed"
assert_contains "${OUT32}" "Bar::foo" "pe demangle"

FILT_OUT="$("${DEFOGGER}" -e "pe load ${TMP}/test32.dll" -e "exports test32.dll Export0003" -e "imports test32.dll CreateFile")"
assert_contains "${FILT_OUT}" "Export0003" "exports filter keeps match"
assert_not_contains "${FILT_OUT}" "Export0000" "exports filter drops non-match"
assert_contains "${FILT_OUT}" "kernel32.dll!CreateFileW" "imports filter keeps match"
assert_not_contains "${FILT_OUT}" "GetProcAddress" "imports filter drops non-match"

BASE_OUT="$("${DEFOGGER}" -e "pe load ${TMP}/test32.dll 0x10000000" -e "sym @TEST32+0x1000" -e "sym 0x10001014")"
assert_contains "${BASE_OUT}" "base=0x0000000010000000" "PE32 explicit base"
assert_contains "${BASE_OUT}" "0x0000000010001000 @TEST32+0x1000" "PE32 case-insensitive stem symbol"
assert_contains "${BASE_OUT}" "0x0000000010001014 (test32.dll!Export0003)" "PE32 sym addr annotation"
echo "PASS: PE32 module model, symbols, offline x/disas, ABI hints"

echo "== 3. PE32+ offline: pe load, modules, imports, sym, x, disas, abi =="
OUT64="$("${DEFOGGER}" \
    -e "pe load ${TMP}/test64.dll" \
    -e "modules" \
    -e "imports test64.dll" \
    -e "exports test64.dll Mangled" \
    -e "sym @test64.dll+0x1234" \
    -e "sym @test64.dll!Export0003" \
    -e "x/8bx @test64.dll+0x1000" \
    -e "disas @test64.dll+0x1000 5" \
    -e "abi" \
    -e "pe info test64.dll")"
assert_contains "${OUT64}" "loaded: base=0x0000000140000000" "PE32+ load base"
assert_contains "${OUT64}" "kind=PE32+" "PE32+ kind"
assert_contains "${OUT64}" "exports=320" "PE32+ export count"
assert_contains "${OUT64}" "imports=3" "PE32+ import count"
assert_contains "${OUT64}" "iat=0x0000000140004200 kernel32.dll!CreateFileW" "PE32+ IAT VA 1"
assert_contains "${OUT64}" "iat=0x0000000140004208 kernel32.dll!GetProcAddress" "PE32+ IAT VA 2"
assert_contains "${OUT64}" "iat=0x0000000140004210 kernel32.dll!#5" "PE32+ IAT VA ordinal"
assert_contains "${OUT64}" "MyClass::MangledMethod" "PE32+ mangled export"
assert_contains "${OUT64}" "0x0000000140001234 @test64.dll+0x1234" "PE32+ @module+offset"
assert_contains "${OUT64}" "0x0000000140001014 @test64.dll!Export0003" "PE32+ @module!export"
assert_contains "${OUT64}" "0x0000000140001000: 55 48 89 e5 ff 51 10 c3" "PE32+ offline x/ bytes"
assert_contains "${OUT64}" "call qword [rcx + 0x10]" "PE32+ 64-bit disas decode"
assert_contains "${OUT64}" "indirect/vtable call (win64: this=rcx; arg1=rdx)" "PE32+ win64 vtable hint"
assert_contains "${OUT64}" "win64 ret (caller cleans stack; shadow rsp+0x20)" "PE32+ win64 ret hint"
assert_contains "${OUT64}" "abi: win64" "PE32+ auto ABI win64"
assert_contains "${OUT64}" "kind=PE32+ machine=0x00008664 base=0x0000000140000000" "PE32+ info"
echo "PASS: PE32+ module model, symbols, offline x/disas, win64 hints"

echo "== 4. Unit-level i386 user_regs_struct32 unpack/repack/detect =="
nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tests/defogger/fixtures/compat32/unit.asm" -o "${TMP}/compat_unit"
chmod +x "${TMP}/compat_unit"
"${TMP}/compat_unit" || fail "compat32 unit driver failed"
echo "PASS: 68-byte user_regs_struct32 unpack/pack/normalize verified"

echo "== 5. Offline ABI profile selection =="
ABI_OUT="$("${DEFOGGER}" -e "abi" -e "abi stdcall" -e "abi fastcall" -e "abi cdecl" -e "abi win64" -e "abi sysv" -e "abi bogus" -e "pe load ${TMP}/test32.dll")"
assert_contains "${ABI_OUT}" "abi: sysv" "default ABI sysv"
assert_contains "${ABI_OUT}" "abi: stdcall" "abi stdcall switch"
assert_contains "${ABI_OUT}" "abi: fastcall" "abi fastcall switch"
assert_contains "${ABI_OUT}" "abi: win64" "abi win64 switch"
assert_contains "${ABI_OUT}" "error: unknown abi" "invalid ABI rejected"
echo "PASS: selectable ABI profiles"

HAVE_M32=0
if command -v gcc >/dev/null 2>&1 && echo 'int main(void){return 0;}' | gcc -m32 -x c - -o "${TMP}/probe32" >/dev/null 2>&1; then
    HAVE_M32=1
fi

if [[ "${HAVE_M32}" == "1" ]]; then
    echo "== 6. Live 32-bit compat (run, breakpoint rewind/set_regs, regs, disas, args, launch, --) =="
    cat > "${TMP}/t32.c" <<'EOF'
static long sys3(long n, long a, long b, long c) {
    long r;
    __asm__ volatile("int $0x80" : "=a"(r) : "a"(n), "b"(a), "c"(b), "d"(c) : "memory");
    return r;
}
__attribute__((noinline)) int add_ints(int a, int b) { return a + b; }
int main(void) {
    sys3(172, 0x59616d61, -1, 0); /* prctl(PR_SET_PTRACER, ANY) */
    sys3(4, 1, (long)"R\n", 2);   /* write(1, "R\n", 2) */
    int r = add_ints(3, 4);
    for (;;) sys3(29, 0, 0, 0);   /* nanosleep loop */
    return r;
}
EOF
    gcc -m32 -O0 -no-pie "${TMP}/t32.c" -o "${TMP}/dd.exe" || fail "32-bit compile failed"
    ADDR="$(nm "${TMP}/dd.exe" | awk '$3=="add_ints"{print $1}')"
    [[ -n "${ADDR}" ]] || fail "add_ints symbol not found"
    EXP_PC="$(python3 -c "print('0x%016x' % int('${ADDR}', 16))")"
    EXP_EIP8="$(python3 -c "print('0x%08x' % int('${ADDR}', 16))")"
    LIVE="$("${DEFOGGER}" \
        -e "run ${TMP}/dd.exe" \
        -e "break 0x${ADDR}" \
        -e "c" \
        -e "regs" \
        -e "disas" \
        -e "abi" \
        -e "args 4" \
        -e "si" \
        -e "regs" \
        -e "abi stdcall" \
        -e "args 3" \
        -e "abi fastcall" \
        -e "args 4" \
        -e "abi win64" \
        -e "args 6" \
        -e "abi sysv" \
        -e "args 8" \
        -e "kill")"
    assert_contains "${LIVE}" "launched pid " "32-bit launch"
    assert_contains "${LIVE}" "hit breakpoint 1 at ${EXP_PC}" "32-bit breakpoint hit at eip"
    assert_contains "${LIVE}" "cs=0x00000023" "32-bit cs=0x23 in regs"
    assert_contains "${LIVE}" "[mode=x86-32/compat]" "32-bit register view marker"
    assert_contains "${LIVE}" "eip=${EXP_EIP8}" "32-bit eip exact value"
    assert_contains "${LIVE}" "push ebp" "32-bit disas decode"
    assert_contains "${LIVE}" "abi: thiscall" "32-bit auto ABI thiscall"
    assert_contains "${LIVE}" "this = 0x" "args thiscall this line"
    assert_contains "${LIVE}" "[ecx]" "args thiscall [ecx]"
    assert_contains "${LIVE}" "[esp+4] = 0x" "args thiscall stack [esp+4]"
    assert_contains "${LIVE}" "(arg1)" "args thiscall arg1 marker"
    assert_contains "${LIVE}" "stepped to 0x00000000" "32-bit single step"
    assert_contains "${LIVE}" "abi: stdcall" "abi stdcall live"
    assert_contains "${LIVE}" "[esp+12] = 0x" "args stdcall [esp+12]"
    assert_contains "${LIVE}" "abi: fastcall" "abi fastcall live"
    assert_contains "${LIVE}" "arg0 = 0x" "args fastcall arg0"
    assert_contains "${LIVE}" "[edx]" "args fastcall arg1 edx"
    assert_contains "${LIVE}" "(arg2)" "args fastcall stack arg2"
    assert_contains "${LIVE}" "abi: win64" "abi win64 live"
    assert_contains "${LIVE}" "[r9]" "args win64 arg3 r9"
    assert_contains "${LIVE}" "[rsp+40] = 0x" "args win64 stack [rsp+40]"
    assert_contains "${LIVE}" "[rsp+48] = 0x" "args win64 stack [rsp+48]"
    assert_contains "${LIVE}" "abi: sysv" "abi sysv live"
    assert_contains "${LIVE}" "[rsp+8] = 0x" "args sysv stack [rsp+8]"
    assert_contains "${LIVE}" "[rsp+16] = 0x" "args sysv stack [rsp+16]"
    # launch alias and `-- <cmd>` launch helper
    ALIAS="$("${DEFOGGER}" -e "launch ${TMP}/dd.exe" -e "regs" -e "kill")"
    assert_contains "${ALIAS}" "launched pid " "launch alias"
    assert_contains "${ALIAS}" "[mode=x86-32/compat]" "launch alias compat32"
    DASH="$("${DEFOGGER}" -e "regs" -e "kill" -- "${TMP}/dd.exe")"
    assert_contains "${DASH}" "launched pid " "defogger -- launch"
    assert_contains "${DASH}" "[mode=x86-32/compat]" "defogger -- compat32"
    echo "PASS: live 32-bit regs/set_regs/disas/args/launch/--"

    name="df$$.exe"
    cp "${TMP}/dd.exe" "${TMP}/$name"
    echo "== 7. Attach by process name (${name}) + auto modules/ABI =="
    mkfifo "${TMP}/ready.fifo"
    "${TMP}/${name}" > "${TMP}/ready.fifo" &
    DDPID=$!
    BG_PIDS+=("${DDPID}")
    read -r READY < "${TMP}/ready.fifo"
    [[ "${READY}" == "R" ]] || fail "${name} did not signal readiness"
    # A later, equally long comm must not be mistaken for our target.
    other="zz$$.exe"
    cp "${TMP}/dd.exe" "${TMP}/$other"
    "${TMP}/$other" > "${TMP}/ready.fifo" &
    BG_PIDS+=("$!")
    read -r READY < "${TMP}/ready.fifo"
    [[ $READY == R ]] || fail 'second fixture did not start'
    ATT="$("${DEFOGGER}" -e "attach ${name}" -e "regs" -e "abi" -e "modules" -e "detach")"
    assert_contains "${ATT}" "pid=${DDPID} " "attach-by-name reported pid/ppid/comm"
    assert_contains "${ATT}" "comm=${name}" "attach-by-name comm"
    assert_contains "${ATT}" "attached pid ${DDPID}" "attach-by-name attached"
    assert_contains "${ATT}" "[mode=x86-32/compat]" "attach-by-name compat regs"
    assert_contains "${ATT}" "abi: thiscall" "attach-by-name auto ABI"
    assert_contains "${ATT}" "kind=ELF32" "attach-by-name module discovery"
    assert_contains "${ATT}" "${TMP}/${name}" "attach-by-name module path"
    "${TMP}/$name" > "${TMP}/ready.fifo" &
    BG_PIDS+=("$!")
    read -r READY < "${TMP}/ready.fifo"
    [[ $READY == R ]] || fail 'duplicate fixture did not start'
    AMBIGUOUS="$("$DEFOGGER" -e "attach $name" -e quit)"
    assert_contains "$AMBIGUOUS" 'multiple processes match; attach by PID' 'ambiguous name rejected'
    [[ $AMBIGUOUS != *'attached pid '* ]] || fail 'ambiguous name selected a process'
    for owned in "${BG_PIDS[@]}"; do
        kill -9 "$owned" 2>/dev/null || true
        wait "$owned" 2>/dev/null || true
    done
    BG_PIDS=()
    echo "PASS: attach by process/module name + auto discovery"

    echo "== 8. Actionable ptrace/Yama diagnostics =="
    ESRCH_OUT="$("${DEFOGGER}" -e "attach 999999999")"
    assert_contains "${ESRCH_OUT}" "error: attach failed (errno 3)" "bad pid errno"
    assert_contains "${ESRCH_OUT}" "hint: ESRCH" "ESRCH diagnostic"
    sleep 30 &
    SLPID=$!
    BG_PIDS+=("${SLPID}")
    sleep 0.1
    YAMA_OUT="$("${DEFOGGER}" -e "attach ${SLPID}" -e "detach")"
    if grep -Fq "error: attach failed" <<< "${YAMA_OUT}"; then
        assert_contains "${YAMA_OUT}" "ptrace_scope" "Yama scope path in diagnostic"
        assert_contains "${YAMA_OUT}" "kernel.yama.ptrace_scope=0" "Yama sysctl remediation"
        assert_contains "${YAMA_OUT}" "CAP_SYS_PTRACE" "CAP_SYS_PTRACE remediation"
        assert_contains "${YAMA_OUT}" "defogger -- <cmd>" "launch-under-defogger remediation"
        assert_contains "${YAMA_OUT}" "Wine guest processes inherit ptrace" "Wine inheritance hint"
    fi
    kill -9 "${SLPID}" 2>/dev/null || true
    wait "${SLPID}" 2>/dev/null || true
    BG_PIDS=()
    echo "PASS: actionable ptrace/Yama diagnostics"
else
    echo "== 6-8. SKIP live 32-bit tests (gcc -m32 unavailable) =="
fi

echo "== 9. Regression smoke: test_mcp.sh + test_ptrace.sh =="
SAPPHIRE="${SAPPHIRE}" DEFOGGER="${DEFOGGER}" bash "${ROOT}/tests/defogger/test_mcp.sh" > "${TMP}/test_mcp.log" 2>&1 || { cat "${TMP}/test_mcp.log" >&2; fail "test_mcp.sh regression"; }
SAPPHIRE="${SAPPHIRE}" DEFOGGER="${DEFOGGER}" bash "${ROOT}/tests/defogger/test_ptrace.sh" > "${TMP}/test_ptrace.log" 2>&1 || { cat "${TMP}/test_ptrace.log" >&2; fail "test_ptrace.sh regression"; }
echo "PASS: test_mcp.sh and test_ptrace.sh regressions"

echo "ALL PE32/PE32+ & COMPAT32 TESTS PASSED!"
