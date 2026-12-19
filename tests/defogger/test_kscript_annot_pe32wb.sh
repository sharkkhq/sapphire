#!/usr/bin/env bash
# tests/defogger/test_kscript_annot_pe32wb.sh — Issues #228/#229 integration suite:
#   Kscript host builtins, annotation persistence/rebase/surfacing, transcript tee,
#   structured JSON/TSV output, doctor, PE32 workbench notes/@module syntax.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-${ROOT}/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_defogger_229.XXXXXX)"
trap 'rm -rf "${TMP}"' EXIT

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

assert_file_contains() {
    local file="$1" needle="$2" msg="$3"
    if ! grep -Fq -- "${needle}" "${file}"; then
        echo "--- file ${file} ---" >&2
        cat "${file}" >&2
        echo "---------------------" >&2
        fail "${msg} (expected '${needle}')"
    fi
}

assert_json_lines() {
    local file="$1" min_count="$2" label="$3"
    python3 - "${file}" "${min_count}" "${label}" <<'PY'
import json, sys
path, min_count, label = sys.argv[1], int(sys.argv[2]), sys.argv[3]
lines = [ln for ln in open(path, errors="replace").read().splitlines()
         if ln.startswith("{") or ln.startswith("[")]
if len(lines) < min_count:
    print(f"FAIL: {label}: expected >= {min_count} JSON lines, got {len(lines)}", file=sys.stderr)
    raise SystemExit(1)
for idx, ln in enumerate(lines):
    try:
        json.loads(ln)
    except Exception as exc:
        print(f"FAIL: {label}: line {idx+1} invalid JSON: {exc}\n{ln[:300]}", file=sys.stderr)
        raise SystemExit(1)
PY
}

[[ -x "${SAPPHIRE}" ]] || fail "sapphire not found at ${SAPPHIRE}"

if [[ -z "${DEFOGGER:-}" ]]; then
    DEFOGGER="${TMP}/defogger"
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/linux_live.asm" -o "${DEFOGGER}"
    chmod +x "${DEFOGGER}"
fi
[[ -x "${DEFOGGER}" ]] || fail "defogger not executable at ${DEFOGGER}"

if [[ -z "${DEFOGGER_WB:-}" ]]; then
    DEFOGGER_WB="${TMP}/defogger-wb"
    nice -n 10 "${SAPPHIRE}" build --target sysv_x64 "${ROOT}/tools/defogger/wb/main.asm" -o "${DEFOGGER_WB}"
    chmod +x "${DEFOGGER_WB}"
fi
[[ -x "${DEFOGGER_WB}" ]] || fail "defogger-wb not executable at ${DEFOGGER_WB}"

echo "== 1. Synthesize PE32 fixture + CPU fixture for live hbreak/transcript checks =="
python3 - "${TMP}" <<'PY'
import struct, sys

def build(path, pe64, code_bytes, num_exports=8):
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

# .text: call Export0003 (RVA 0x1014); ret; ... at 0x1014: mov eax, 0x2a; ret
code = bytearray(0x40)
code[0:6] = bytes.fromhex('e8 0f 00 00 00 c3')
code[0x14:0x1a] = bytes.fromhex('b8 2a 00 00 00 c3')
build(sys.argv[1] + '/small32.dll', False, bytes(code))
PY
nice -n 10 "${SAPPHIRE}" build --target sysv_x64 \
    "${ROOT}/tests/defogger/fixtures/cpu/basic.asm" -o "${TMP}/basic"
chmod +x "${TMP}/basic"
echo "PASS: PE32 and live CPU fixtures built"

echo "== 2. Kscript host builtins =="
KS_OUT="${TMP}/ks_builtin_out.txt"
KS_SCRIPT="${TMP}/builtins.ks"
python3 - "${KS_SCRIPT}" "${KS_OUT}" <<'PY'
import sys
script, out = sys.argv[1], sys.argv[2]
lines = [
    'assert { mod_count() 1 = } "mod_count"',
    'assert { mod_base("small32.dll") 0x400000 = } "mod_base"',
    'assert { mod_size("small32.dll") 0x5000 = } "mod_size"',
    'assert { export_va("small32.dll", "Export0003") 0x401014 = } "export_va"',
    'assert { sym_va("@small32.dll+0x1014") 0x401014 = } "sym_va"',
    'assert { xref_count(0x401014) 1 = } "xref_count"',
    'assert { func_count() 2 = } "func_count"',
    'assert { find_str("Export0003") 0x4020c7 = } "find_str"',
    'assert { find_imm(0x2a) 0x401015 = } "find_imm"',
    'assert { mem_u32(0x401014) 0x2ab8 = } "mem_u32"',
    'assert { mem_u64(0x401014) 0xc30000002ab8 = } "mem_u64"',
    f'assert {{ file_write("{out}", "hello") 5 = }} "file_write"',
    f'assert {{ file_append("{out}", " world") 6 = }} "file_append"',
    'assert { exec_cmd("comment 0x401014 exec annotation") 0 = } "exec_cmd"',
    'assert { 0 3 times { mod_count() + } 3 = } "loop builtin"',
]
open(script, 'w').write('\n'.join(lines) + '\n')
PY
KS_OUTPUT="$("${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "source ${KS_SCRIPT}" \
    -e "annot list")"
assert_contains "${KS_OUTPUT}" "kscript ok (assertions passed: 15)" "all Kscript builtins asserted"
assert_contains "${KS_OUTPUT}" "commented 0x0000000000401014: exec annotation" "exec_cmd invoked defogger command"
assert_contains "${KS_OUTPUT}" "CMT=1" "exec_cmd annotation recorded"
[[ "$(cat "${KS_OUT}" 2>/dev/null)" == "hello world" ]] || fail "file_write/file_append content mismatch"
cat > "${TMP}/bad_assert.ks" <<'KS'
assert { mod_count() 99 = } "must fail"
KS
set +e
BAD_OUT="$("${DEFOGGER}" -e "pe load ${TMP}/small32.dll" -e "source ${TMP}/bad_assert.ks" 2>&1)"
BAD_RC=$?
set -e
[[ ${BAD_RC} -ne 0 ]] || fail "failing Kscript assertion returned success"
assert_contains "${BAD_OUT}" "ASSERT FAIL" "failing assertion reports ASSERT FAIL"
echo "PASS: Kscript builtins + assert failure path"

echo "== 3. Persistent annotations: rename/comment/bookmark/type/save/rebase/display =="
ANN_NOTES="${TMP}/ann.notes"
ANN_OUT="$("${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "rename 0x401000 main_x" \
    -e 'comment 0x401000 "main body"' \
    -e "rename 0x401014 target_x" \
    -e 'comment 0x401014 "target body"' \
    -e "bookmark add 0x401000 entry_bm" \
    -e "type define MyRec { a:u32; b:u16; }" \
    -e "annot save ${ANN_NOTES}" \
    -e "sym target_x" \
    -e "disas 0x401014 2" \
    -e "funcs" \
    -e "xref 0x401014" \
    -e "callers 0x401014" \
    -e "callees 0x401000" \
    -e "bookmark list" \
    -e "annot list")"
assert_contains "${ANN_OUT}" "renamed 0x0000000000401014 -> target_x" "rename command"
assert_contains "${ANN_OUT}" "commented 0x0000000000401014: target body" "comment quote stripping"
assert_contains "${ANN_OUT}" "bookmark entry_bm at 0x0000000000401000" "bookmark add"
assert_contains "${ANN_OUT}" "defined type MyRec size=8 fields=2 align=4" "type define"
assert_contains "${ANN_OUT}" "0x0000000000401014 target_x" "sym shows rename"
assert_contains "${ANN_OUT}" "target_x:  ; target body" "disas shows rename/comment"
assert_contains "${ANN_OUT}" "main_x" "funcs shows caller rename"
assert_contains "${ANN_OUT}" "target_x" "funcs shows callee rename"
assert_contains "${ANN_OUT}" "target body" "funcs shows target comment"
assert_contains "${ANN_OUT}" "xref 0x0000000000401014: target_x  ; target body" "xref header annotation"
assert_contains "${ANN_OUT}" "sym=main_x" "xref caller annotation"
assert_contains "${ANN_OUT}" "caller 0x0000000000401000 (main_x) calls 0x0000000000401014  ; target_x  ; target body" "callers annotation"
assert_contains "${ANN_OUT}" "callees of 0x0000000000401000 main_x:" "callees header annotation"
assert_contains "${ANN_OUT}" "callee 0x0000000000401014 target_x" "callees row annotation"
assert_contains "${ANN_OUT}" "bookmark entry_bm at 0x0000000000401000" "bookmark list"
assert_contains "${ANN_OUT}" "annotations:  SYM=2 CMT=2 BMK=1 TYPE=1" "annotation counts"
assert_file_contains "${ANN_NOTES}" "DEFOGGER_ANNOT v1" "notes header"
assert_file_contains "${ANN_NOTES}" "SYM 0x0000000000001000 0x0000000000401000 small32 main_x" "notes SYM module/rva"
assert_file_contains "${ANN_NOTES}" "CMT 0x0000000000001014 0x0000000000401014 small32 target body" "notes CMT module/rva"
assert_file_contains "${ANN_NOTES}" "BMK 0x0000000000001000 0x0000000000401000 small32 entry_bm" "notes BMK module/rva"
assert_file_contains "${ANN_NOTES}" "TYPE 0x0000000000000000 0x0000000000000000 - define MyRec { a:u32; b:u16; }" "notes TYPE entry"
if grep -Fq '"target body"' "${ANN_NOTES}"; then fail "comment quotes were not stripped from persisted notes"; fi

REB_OUT="$("${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll 0x7a350000" \
    -e "annot load ${ANN_NOTES}" \
    -e "sym target_x" \
    -e "disas 0x7a351014 2" \
    -e "funcs" \
    -e "bookmark list" \
    -e "type list")"
assert_contains "${REB_OUT}" "loaded: base=0x000000007a350000" "rebase load"
assert_contains "${REB_OUT}" "loaded 6 annotations from ${ANN_NOTES}" "annot load count"
assert_contains "${REB_OUT}" "0x000000007a351014 target_x" "rebased symbol resolution"
assert_contains "${REB_OUT}" "target_x:  ; target body" "rebased disas annotation"
assert_contains "${REB_OUT}" "0x000000007a351000..0x000000007a351014 main_x" "rebased funcs annotation"
assert_contains "${REB_OUT}" "bookmark entry_bm at 0x000000007a351000" "rebased bookmark"
assert_contains "${REB_OUT}" "type MyRec size=8 fields=2 align=4" "TYPE restored from notes"

AUTO_DIR="${TMP}/auto"
mkdir -p "${AUTO_DIR}"
cp "${TMP}/small32.dll" "${AUTO_DIR}/small32.dll"
cp "${ANN_NOTES}" "${AUTO_DIR}/small32.dll.defogger.notes"
AUTO_OUT="$("${DEFOGGER}" \
    -e "open ${AUTO_DIR}/small32.dll" \
    -e "sym target_x" \
    -e "disas 0x401014 1" \
    -e "rename 0x401000 auto_saved")"
assert_contains "${AUTO_OUT}" "0x0000000000401014 target_x" "auto-loaded notes symbol"
assert_contains "${AUTO_OUT}" "target_x:  ; target body" "auto-loaded notes comment"
assert_file_contains "${AUTO_DIR}/small32.dll.defogger.notes" "auto_saved" "auto-save on exit"

HB_NOTES="${TMP}/basic.ann.notes"
"${DEFOGGER}" -e "open ${TMP}/basic" \
    -e "rename 0x400123 add_ten_x" \
    -e 'comment 0x400123 "adds ten"' \
    -e "annot save ${HB_NOTES}" >/dev/null
HB_OUT="$("${DEFOGGER}" \
    -e "run ${TMP}/basic" \
    -e "annot load ${HB_NOTES}" \
    -e "hbreak 0x400123" \
    -e "c" \
    -e "kill")"
assert_contains "${HB_OUT}" "hbreak 1 at 0x0000000000400123 (add_ten_x)  ; adds ten" "hbreak set shows annotation"
assert_contains "${HB_OUT}" "hit hbreak 1 at 0x0000000000400123 (add_ten_x)  ; adds ten" "hbreak hit shows annotation"
echo "PASS: annotations persistence, rebase, display, auto-load/save, hbreak"

echo "== 4. Transcript tee =="
TR_LOG="${TMP}/transcript.log"
cat > "${TMP}/tr_input.ks" <<'KS'
p { mod_count() }
KS
TR_OUT="$("${DEFOGGER}" \
    -e "transcript start ${TR_LOG}" \
    -e "transcript status" \
    -e "pe load ${TMP}/small32.dll" \
    -e "modules" \
    -e "source ${TMP}/tr_input.ks" \
    -e "transcript stop" \
    -e "transcript status")"
assert_contains "${TR_OUT}" "transcript started: ${TR_LOG}" "transcript start"
assert_contains "${TR_OUT}" "transcript: active ${TR_LOG}" "transcript status active"
assert_contains "${TR_OUT}" "transcript stopped: ${TR_LOG}" "transcript stop"
assert_contains "${TR_OUT}" "transcript: off" "transcript status off"
assert_file_contains "${TR_LOG}" "DEFOGGER_TRANSCRIPT v1" "transcript version header"
assert_file_contains "${TR_LOG}" "# CMD: pe load ${TMP}/small32.dll" "transcript command log"
assert_file_contains "${TR_LOG}" "# target: os=linux bitness=32 abi=thiscall mode=offline pid=0 wine=0 compat32=0" "transcript target metadata"
assert_file_contains "${TR_LOG}" "# module: base=0x0000000000400000 size=0x0000000000005000 format=PE32 path=${TMP}/small32.dll" "transcript module metadata"
assert_file_contains "${TR_LOG}" "# CMD: modules" "transcript modules command"
assert_file_contains "${TR_LOG}" "base=0x0000000000400000 vend=0x0000000000405000 size=0x0000000000005000 kind=PE32 exports=8 imports=3 path=${TMP}/small32.dll" "transcript modules output"
assert_file_contains "${TR_LOG}" "# kscript: ${TMP}/tr_input.ks" "transcript script input"
assert_file_contains "${TR_LOG}" "# CMD: transcript stop" "transcript stop command logged"

TR2_LOG="${TMP}/transcript_eof.log"
"${DEFOGGER}" \
    -e "transcript start ${TR2_LOG}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "modules" >/dev/null
[[ -s "${TR2_LOG}" ]] || fail "transcript not flushed/closed on EOF"
assert_file_contains "${TR2_LOG}" "# CMD: modules" "transcript EOF command log"
echo "PASS: transcript start/stop/status, metadata, module/script log, clean close"

echo "== 5. Doctor command =="
DOC_IDLE="$("${DEFOGGER}" -e "doctor" -e "doctor --json" -e "doctor --tsv")"
assert_contains "${DOC_IDLE}" "mode=idle live=false" "doctor idle text mode"
assert_contains "${DOC_IDLE}" "hw slots: 4/4 free (0/4 used)" "doctor DR slots"
assert_contains "${DOC_IDLE}" "preset: linux" "doctor preset"
assert_contains "${DOC_IDLE}" "annotations: SYM=0 CMT=0 BMK=0 TYPE=0" "doctor idle annotations"
assert_contains "${DOC_IDLE}" "modules: 0" "doctor idle modules"
DOC_OUT="${TMP}/doctor_offline.out"
"${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "annot load ${ANN_NOTES}" \
    -e "doctor" \
    -e "doctor --json" \
    -e "doctor --tsv" > "${DOC_OUT}"
DOC_TEXT="$(cat "${DOC_OUT}")"
assert_contains "${DOC_TEXT}" "bitness=32-bit" "doctor bitness"
assert_contains "${DOC_TEXT}" "abi=thiscall" "doctor ABI"
assert_contains "${DOC_TEXT}" "mode=offline" "doctor mode"
assert_contains "${DOC_TEXT}" "compat32: true" "doctor WoW64/compat32"
assert_contains "${DOC_TEXT}" "annotations: SYM=2 CMT=2 BMK=1 TYPE=1" "doctor annotation counts"
assert_contains "${DOC_TEXT}" "format=PE32" "doctor module format"
assert_json_lines "${DOC_OUT}" 1 "doctor JSON"
python3 - "${DOC_OUT}" "${TMP}/small32.dll" <<'PY'
import json, sys
lines = [ln for ln in open(sys.argv[1]).read().splitlines() if ln.startswith('{')]
docs = [json.loads(ln) for ln in lines]
d = next(x for x in docs if x.get('mode') == 'offline')
assert d['bits'] == 32 and '32-bit' in d['bitness'], d
assert d['abi'] == 'thiscall' and d['compat32'] is True, d
assert d['mode'] == 'offline' and d['live'] is False, d
assert d['bp_mode'] == 'auto' and d['exception_preset'] == 'linux', d
assert d['hw_slots_free'] == 4 and d['hw_slots_used'] == 0 and d['hw_slots_total'] == 4, d
assert d['annotation_symbols'] == 2 and d['annotation_comments'] == 2, d
assert d['annotation_bookmarks'] == 1 and d['annotation_types'] == 1, d
assert d['file'] == sys.argv[2], d
assert len(d['modules']) == 1 and d['modules'][0]['format'] == 'PE32', d
assert d['modules'][0]['base'] == '0x0000000000400000', d
PY
echo "PASS: doctor idle/offline text/JSON/TSV fields"

echo "== 6. Structured JSON/TSV output for offline analysis commands =="
STRUCT_OUT="${TMP}/struct_offline.out"
"${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "annot load ${ANN_NOTES}" \
    -e "modules --json" -e "modules --tsv" \
    -e "exports small32.dll --json" -e "exports small32.dll --tsv" \
    -e "imports small32.dll --json" -e "imports small32.dll --tsv" \
    -e "maps --json" -e "maps --tsv" \
    -e "sym --json" -e "sym --tsv" \
    -e "disas 0x401014 2 --json" -e "disas 0x401014 2 --tsv" \
    -e "x/2gx 0x401014 --json" -e "x/4wx 0x401014 --tsv" \
    -e "strings --json" -e "strings --tsv" \
    -e "xref 0x401014 --json" -e "xref 0x401014 --tsv" \
    -e "funcs --json" -e "funcs --tsv" \
    -e "callers 0x401014 --json" -e "callers 0x401014 --tsv" \
    -e "callees 0x401000 --json" -e "callees 0x401000 --tsv" \
    -e "cfg 0x401000 --json" -e "cfg 0x401000 --tsv" \
    -e "fmt text" -e "fmt json" -e "fmt tsv" > "${STRUCT_OUT}"
assert_json_lines "${STRUCT_OUT}" 14 "offline structured JSON"
STRUCT_TEXT="$(cat "${STRUCT_OUT}")"
assert_contains "${STRUCT_TEXT}" '{"fmt":"json"}' "fmt json"
assert_contains "${STRUCT_TEXT}" $'fmt\ttsv' "fmt tsv"
assert_contains "${STRUCT_TEXT}" $'rva\tva\tordinal\tname\tforwarder' "exports TSV header"
assert_contains "${STRUCT_TEXT}" $'iat\tdll\tname\tordinal' "imports TSV header"
assert_contains "${STRUCT_TEXT}" $'va\tfile_off\tsection\tenc\ttext' "strings TSV header"
assert_contains "${STRUCT_TEXT}" $'0x0000000000401014\tb82a000000\tmov eax, 0x2a\t' "disas TSV row"
echo "PASS: offline modules/exports/imports/maps/sym/disas/x/strings/xref/funcs/callers/callees/cfg JSON+TSV"

echo "== 7. Structured JSON/TSV output for live maps/threads/breakpoints/doctor =="
LIVE_OUT="${TMP}/struct_live.out"
"${DEFOGGER}" \
    -e "run ${TMP}/basic" \
    -e "break 0x400123" \
    -e "hbreak 0x400102" \
    -e "maps --json" -e "maps --tsv" \
    -e "info threads --json" -e "threads --json" -e "info threads --tsv" \
    -e "info break --json" -e "info break --tsv" \
    -e "bp status --json" -e "bp status --tsv" \
    -e "doctor --json" -e "doctor --tsv" \
    -e "kill" > "${LIVE_OUT}"
assert_json_lines "${LIVE_OUT}" 6 "live structured JSON"
python3 - "${LIVE_OUT}" <<'PY'
import json, sys
lines = [ln for ln in open(sys.argv[1]).read().splitlines() if ln.startswith('{')]
objs = [json.loads(ln) for ln in lines]
maps = next(x for x in objs if 'maps' in x)
assert len(maps['maps']) > 0 and 'start' in maps['maps'][0] and 'perms' in maps['maps'][0], maps
thr = next(x for x in objs if 'threads' in x)
assert len(thr['threads']) == 1 and thr['threads'][0]['current'] is True, thr
ib = next(x for x in objs if 'breakpoints' in x)
assert ib['hw_slots_used'] == 1 and len(ib['breakpoints']) == 2, ib
assert {b['kind'] for b in ib['breakpoints']} == {'sw', 'hw'}, ib
bps = next(x for x in objs if 'bindings' in x)
assert len(bps['bindings']) == 2 and bps['hw_slots_used'] == 1, bps
doc = next(x for x in objs if 'mode' in x and 'annotation_symbols' in x)
assert doc['live'] is True and doc['mode'] == 'live' and doc['bits'] == 64, doc
PY
LIVE_TEXT="$(cat "${LIVE_OUT}")"
assert_contains "${LIVE_TEXT}" $'start\tend\tperms\toffset\tpath' "maps TSV header"
assert_contains "${LIVE_TEXT}" $'id\ttid\trip\tcurrent' "threads TSV header"
assert_contains "${LIVE_TEXT}" $'id\tkind\taddr\thits\tslot\tenabled\ttracepoint' "info break TSV header"
assert_contains "${LIVE_TEXT}" $'bp_mode\texception_preset\thw_slots_used\thw_slots_free' "bp status TSV header"
echo "PASS: live maps/threads/info break/bp status/doctor JSON+TSV"

echo "== 8. defogger-wb PE32 loader, exports/imports, shared notes, @mod syntax =="
WB_OUT="${TMP}/wb_inspect.json"
"${DEFOGGER_WB}" inspect "${TMP}/small32.dll" > "${WB_OUT}"
python3 - "${WB_OUT}" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d['format'] == 'PE32' and d['arch'] == 'x86_32' and d['bits'] == 32, d
assert d['entry'] == '0x401000' and d['sections'] == 3, d
assert d['functions'] >= 2, d
PY
python3 - "${DEFOGGER_WB}" "${TMP}/small32.dll" <<'PY'
import json, subprocess, sys
wb, path = sys.argv[1], sys.argv[2]
def run(*args):
    return json.loads(subprocess.check_output([wb, *args], text=True))
ex = run('exports', path)
assert ex['total'] == 2, ex
e3 = [e for e in ex['exports'] if e['name'] == 'Export0003']
assert e3 and e3[0]['va'] == '0x401014', ex['exports'][:8]
assert any(e['name'] == '?MangledMethod@MyClass@@QEAAHXXZ' for e in ex['exports']), ex
im = run('imports', path)
assert im['total'] == 3, im
names = {x['name'] for x in im['imports']}
assert 'kernel32.dll!CreateFileW' in names and 'kernel32.dll!GetProcAddress' in names, names
assert any(x['name'].endswith('#5') for x in im['imports']), im
sec = run('sections', path)
assert [s['name'] for s in sec['sections']] == ['.text', '.rdata', '.data'], sec
fn = run('funcs', path, '--filter', '_start')
assert fn['total'] >= 1 and len(fn['functions']) == 1 and fn['functions'][0]['va'] == '0x401000', fn
st = run('strings', path)
assert any(s['text'] == 'Export0003' for s in st['strings']), st
PY
# Annotations: explicit -a, disas comment, @mod+rva and @mod!export, auto notes
python3 - "${DEFOGGER_WB}" "${TMP}/small32.dll" "${ANN_NOTES}" <<'PY'
import json, subprocess, sys
wb, path, notes = sys.argv[1], sys.argv[2], sys.argv[3]
def run(*args):
    return json.loads(subprocess.check_output([wb, *args], text=True))
ann = run('annotations', path, '-a', notes)
assert ann['total'] == 6, ann
kinds = {a['kind'] for a in ann['annotations']}
assert kinds == {'sym', 'cmt', 'bmk', 'type'}, kinds
texts = {a['text'] for a in ann['annotations']}
assert 'main_x' in texts and 'target_x' in texts and 'target body' in texts, texts
dis = run('disas', path, '@small32+0x1014', '2', '-a', notes)
assert dis['va'] == '0x401014' and dis['arch'] == 'x86_32', dis
assert dis['instructions'][0].get('comment') == 'target body', dis
dis2 = run('disas', path, '@small32!Export0003', '2')
assert dis2['va'] == '0x401014', dis2
fn = run('funcs', path, '-a', notes)
assert fn['total'] >= 1, fn
f0 = next(f for f in fn['functions'] if f['va'] == '0x401000')
assert f0['name'] == 'main_x' and f0.get('comment') == 'main body', f0
doc = run('doctor', path)
assert isinstance(doc.get('findings'), list), doc
PY
WB_AUTO="${TMP}/wbauto"
mkdir -p "${WB_AUTO}"
cp "${TMP}/small32.dll" "${WB_AUTO}/small32.dll"
cp "${ANN_NOTES}" "${WB_AUTO}/small32.dll.defogger.notes"
WB_AOUT="$("${DEFOGGER_WB}" annotations "${WB_AUTO}/small32.dll")"
assert_contains "${WB_AOUT}" '"total":6' "workbench auto notes .defogger.notes"
WB_NOTES_DIR="${TMP}/wbnotes"
mkdir -p "${WB_NOTES_DIR}"
cp "${TMP}/small32.dll" "${WB_NOTES_DIR}/small32.dll"
cp "${ANN_NOTES}" "${WB_NOTES_DIR}/small32.dll.notes"
WB_NOUT="$("${DEFOGGER_WB}" annotations "${WB_NOTES_DIR}/small32.dll")"
assert_contains "${WB_NOUT}" '"total":6' "workbench auto notes .notes fallback"
echo "PASS: workbench PE32 inspect/exports/imports/sections/funcs/strings/doctor, notes -a/auto, @mod+rva/@mod!export"

echo "== 9. Adversarial regressions for #228/#229 audit findings =="
ADV_KS="${TMP}/adv_builtins.ks"
python3 - "${ADV_KS}" <<'PY'
import sys
z = ' '.join(['0'] * 63)
drops = ' '.join(['drop'] * 64)
lines = [
    f': deep ( -- ) {{ {z} mod_base("small32.dll") {drops} }}',
    'assert { deep mod_count() 1 = } "depth64 mod_base call-stack"',
    'assert { mod_base(12345) 0 = } "mod_base non-bytes"',
    'assert { mod_size(12345) 0 = } "mod_size non-bytes"',
    'assert { export_va(12345, 678) 0 = } "export_va non-bytes"',
    'assert { sym_va(12345) 0 = } "sym_va non-bytes"',
    'assert { find_str(12345) 0 = } "find_str non-bytes"',
    'assert { file_write(12345, 678) 0 = } "file_write non-bytes"',
    'assert { file_append(12345, 678) 0 = } "file_append non-bytes"',
    'assert { exec_cmd(12345) 0 = } "exec_cmd non-bytes"',
    'assert { exec_cmd("kscript 1 +") 0 = } "exec_cmd rejects kscript"',
    'assert { exec_cmd("  KsCrIpT 1 +") 0 = } "exec_cmd rejects case/ws kscript"',
    'assert { exec_cmd("  source /nonexistent.ks") 0 = } "exec_cmd rejects source"',
    'assert { exec_cmd("eval 1 2 +") 0 = } "exec_cmd rejects eval"',
    'assert { exec_cmd("assert 1 = 1") 0 = } "exec_cmd rejects assert"',
    'assert { exec_cmd("cond 1 reg.rax 0 =") 0 = } "exec_cmd rejects cond"',
    'assert { mod_count() 1 = } "outer VM intact after exec_cmd rejects"',
]
open(sys.argv[1], 'w').write('\n'.join(lines) + '\n')
PY
ADV_OUT="$("${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "source ${ADV_KS}" \
    -e "annot list")"
assert_contains "${ADV_OUT}" "kscript ok (assertions passed: 16)" "depth-64 + tag/exec_cmd guards"
if grep -Fq "unknown command: kscript" <<< "${ADV_OUT}"; then fail "blocked kscript exec_cmd reached dispatcher"; fi

LONG_COMMENT="$(python3 -c 'print("L" * 1200)')"
LONG_NOTES="${TMP}/long_comment.notes"
LONG_OUT="$("${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e "comment 0x401000 ${LONG_COMMENT}" \
    -e "annot save ${LONG_NOTES}" \
    -e "annot list")"
assert_contains "${LONG_OUT}" "saved 1 annotations to ${LONG_NOTES}" "1200-byte comment save"
assert_contains "${LONG_OUT}" "annotations:  SYM=0 CMT=1 BMK=0 TYPE=0" "1200-byte comment count"
assert_file_contains "${LONG_NOTES}" "${LONG_COMMENT}" "1200-byte comment persisted intact"

INJ_NOTES="${TMP}/inject.notes"
INJ_OUT="$("${DEFOGGER}" \
    -e "pe load ${TMP}/small32.dll" \
    -e $'comment 0x401000 safe\nSYM 0x0000000000000000 0x0000000000000000 - forged' \
    -e $'bookmark add 0x401000 bad\x01label' \
    -e $'rename 0x401000 bad\x01name' \
    -e "annot save ${INJ_NOTES}" \
    -e "annot list")"
if grep -Fq "forged" "${INJ_NOTES}"; then fail "newline injection reached notes file"; fi
assert_contains "${INJ_OUT}" "annotations:  SYM=0 CMT=0 BMK=0 TYPE=0" "control-byte annotations rejected"

TR_A="${TMP}/tr_a.log"
TR_B="${TMP}/tr_b.log"
TR_DBL="$("${DEFOGGER}" \
    -e "transcript start ${TR_A}" \
    -e "transcript start ${TR_B}" \
    -e "transcript status" \
    -e "transcript stop" \
    -e "transcript status")"
assert_contains "${TR_DBL}" "transcript started: ${TR_A}" "first transcript start"
assert_contains "${TR_DBL}" "transcript started: ${TR_B}" "second transcript start"
assert_contains "${TR_DBL}" "transcript: active ${TR_B}" "second transcript active"
assert_contains "${TR_DBL}" "transcript stopped: ${TR_B}" "second transcript stop"
assert_contains "${TR_DBL}" "transcript: off" "transcript off after stop"
assert_file_contains "${TR_A}" "DEFOGGER_TRANSCRIPT v1" "first transcript header"
assert_file_contains "${TR_B}" "DEFOGGER_TRANSCRIPT v1" "second transcript header"

TR_REPEAT_S="${TMP}/tr_repeat.kdb"
TR_REPEAT_LOG="${TMP}/tr_repeat.log"
python3 - "${TR_REPEAT_S}" "${TR_REPEAT_LOG}" <<'PY'
import sys
with open(sys.argv[1], 'w') as f:
    for _ in range(64):
        f.write(f'transcript start {sys.argv[2]}\n')
    f.write('transcript stop\n')
PY
TR_REPEAT_OUT="$( (ulimit -n 32; "${DEFOGGER}" -e "source ${TR_REPEAT_S}") 2>&1 )"
if grep -Fq "failed to open transcript file" <<< "${TR_REPEAT_OUT}"; then fail "transcript start leaked FDs"; fi
assert_contains "${TR_REPEAT_OUT}" "transcript stopped: ${TR_REPEAT_LOG}" "repeated transcript start clean stop"
assert_file_contains "${TR_REPEAT_LOG}" "DEFOGGER_TRANSCRIPT v1" "repeated transcript header"

STEM_NOTES="${TMP}/stem_match.notes"
cat > "${STEM_NOTES}" <<'EOF'
DEFOGGER_ANNOT v1
SYM 0x0000000000001014 0x0000000000001014 small32 rebased_sym
BMK 0x0000000000000000 0x0000000000000000 small32 base_bm
CMT 0x0000000000001014 0x0000000000001014 other_mod wrong_stem
EOF
STEM_OUT="$("${DEFOGGER_WB}" annotations "${TMP}/small32.dll" -a "${STEM_NOTES}")"
assert_contains "${STEM_OUT}" '"va":"0x401014","text":"rebased_sym"' "workbench stem rebase"
assert_contains "${STEM_OUT}" '"va":"0x400000","text":"base_bm"' "workbench rva=0 stem rebase"
assert_contains "${STEM_OUT}" '"va":"0x1014","text":"wrong_stem"' "workbench mismatched stem not rebased"

BAD_OPT="${TMP}/bad_opt64.dll"
BAD_NAMES="${TMP}/bad_names64.dll"
python3 - "${BAD_OPT}" "${BAD_NAMES}" <<'PY'
import struct, sys
bad_opt, bad_names = sys.argv[1], sys.argv[2]

# 1) PE32+ with opt_sz=96 and a bogus export directory (NumberOfNames=0xFFFFFFFF)
buf = bytearray(0x2000)
buf[0:2] = b'MZ'
e_lfanew = 0x80
struct.pack_into('<I', buf, 0x3c, e_lfanew)
buf[e_lfanew:e_lfanew+4] = b'PE\0\0'
coff = e_lfanew + 4
struct.pack_into('<HHIIIHH', buf, coff, 0x8664, 0, 0, 0, 0, 96, 0x202)
opt = coff + 20
struct.pack_into('<H', buf, opt, 0x20b)
struct.pack_into('<I', buf, opt+16, 0x1000)
struct.pack_into('<Q', buf, opt+24, 0x140000000)
struct.pack_into('<I', buf, opt+108, 1)            # past declared opt_sz
struct.pack_into('<II', buf, opt+112, 0x1000, 0x200)
struct.pack_into('<IIHHIIIIIII', buf, 0x1000, 0, 0, 0, 0, 0, 1, 1, 0xffffffff, 0x1100, 0x1200, 0x1300)
struct.pack_into('<I', buf, 0x1100, 0)
open(bad_opt, 'wb').write(buf)

# 2) Valid PE32+ with export NumberOfNames=0xFFFFFFFF; tables sit at EOF so bounds break fast
buf = bytearray(0x1400)
buf[0:2] = b'MZ'
struct.pack_into('<I', buf, 0x3c, e_lfanew)
buf[e_lfanew:e_lfanew+4] = b'PE\0\0'
opt_size = 240
struct.pack_into('<HHIIIHH', buf, coff, 0x8664, 1, 0, 0, 0, opt_size, 0x202)
struct.pack_into('<H', buf, opt, 0x20b)
struct.pack_into('<I', buf, opt+16, 0x1000)
struct.pack_into('<Q', buf, opt+24, 0x140000000)
struct.pack_into('<I', buf, opt+108, 16)
ddir = opt + 112
struct.pack_into('<II', buf, ddir, 0x1000, 0x200)
sec_off = opt + opt_size
buf[sec_off:sec_off+8] = b'.rdata\x00\x00'
struct.pack_into('<IIII', buf, sec_off+8, 0x1000, 0x1000, 0x1000, 0x400)
struct.pack_into('<I', buf, sec_off+36, 0x40000040)
struct.pack_into('<IIHHIIIIIII', buf, 0x400, 0, 0, 0, 0, 0, 1, 1, 0xffffffff, 0x1040, 0x1ff0, 0x1f80)
struct.pack_into('<I', buf, 0x440, 0)
open(bad_names, 'wb').write(buf)
PY
BAD_OPT_OUT="$(timeout 10 "${DEFOGGER_WB}" inspect "${BAD_OPT}")"
python3 - "${BAD_OPT_OUT}" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d['format'] != 'PE32+', d
PY
BAD_NAMES_OUT="$(timeout 10 "${DEFOGGER_WB}" inspect "${BAD_NAMES}")"
python3 - "${BAD_NAMES_OUT}" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d['format'] == 'PE32+', d
assert d['bytes'] == 0x1400, d
PY
echo "PASS: depth-64 builtin, tag/exec_cmd guards, 1200B comment+injection, transcript double-start+FD guard, stem rebase, crafted PE bounds/DoS"
echo "=== ALL KSCRIPT / ANNOTATION / PE32 WORKBENCH TESTS PASSED ==="
