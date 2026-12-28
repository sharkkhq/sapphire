#!/usr/bin/env bash
# tests/test_std_code_scan.sh — Dual-Arch Verification Suite for std/parse/code_scan
# Verifies:
#   1. 0-byte import across all 6 ABIs.
#   2. `sapphire check --profile stdlib` clean across all 6 ABIs.
#   3. Dual-arch runtime behavior (sysv_x64 native + aapcs64 QEMU) for
#      detect_lang, is_binary, scan_symbols (Python, Rust, Go, JS/TS, C/C++,
#      Hydro, Sapphire asm, Markdown, Shell + edge cases), and
#      format_compact_summary (cap safety, no mid-identifier splits, dedupe).
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_code_scan.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_code_scan.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

TARGETS="sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64"

echo "=== 1. Zero-Byte Import Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/parse/code_scan.hydro" as scan
EOF
for abi in $TARGETS; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done
echo "PASS: std/parse/code_scan.hydro emits 0 bytes on import across all 6 ABIs."

echo "=== 2. --profile stdlib Check Across All 6 ABIs ==="
check_out=$("$SAPPHIRE" check --profile stdlib --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 std/parse/code_scan.hydro 2>&1)
printf '%s\n' "$check_out"
if printf '%s\n' "$check_out" | grep -qE 'VIOLATED|UNPROVEN|error:'; then
	echo "FAIL: check reported violations or errors"
	exit 1
fi
targets=$(printf '%s\n' "$check_out" | grep -c '^# target: ' || true)
if [ "$targets" -ne 6 ]; then
	echo "FAIL: expected 6 target summaries (got $targets)"
	exit 1
fi
clean=$(printf '%s\n' "$check_out" | grep -cE '^# check summary: [0-9]+ proven, 0 violated, 0 unproven, 0 findings$' || true)
if [ "$clean" -ne 6 ]; then
	echo "FAIL: expected 6 clean target summaries with 0 violated, 0 unproven, 0 findings (got $clean)"
	exit 1
fi
echo "PASS: 0 violated, 0 unproven, 0 findings across all 6 ABIs."

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/code_scan_test.hydro" <<'HYDRO'
import "std/parse/code_scan.hydro" as scan

region text

function _slen(s: *const u8): usize
	local i: usize = 0
	while s[i] ~= 0 do
		i += 1
	end
	return i
end

function _slice_eq(src: *const u8, off: u32, len: u32, exp: *const u8, exp_len: usize): bool
	if (len as usize) ~= exp_len then
		return false
	end
	local i: usize = 0
	while i < exp_len do
		if src[(off as usize) + i] ~= exp[i] then
			return false
		end
		i += 1
	end
	return true
end

function _sym_ok(src: *const u8, syms: *const scan.CodeSymbol, idx: usize, kind: u16, flags: u16, exp: *const u8): bool
	if syms[idx].kind ~= kind then
		return false
	end
	if syms[idx].flags ~= flags then
		return false
	end
	return _slice_eq(src, syms[idx].name_off, syms[idx].name_len, exp, _slen(exp))
end

function _parent_ok(src: *const u8, syms: *const scan.CodeSymbol, idx: usize, exp: *const u8): bool
	return _slice_eq(src, syms[idx].parent_off, syms[idx].parent_len, exp, _slen(exp))
end

function _buf_eq(buf: *const u8, len: usize, exp: *const u8): bool
	local n: usize = _slen(exp)
	if len ~= n then
		return false
	end
	local i: usize = 0
	while i < n do
		if buf[i] ~= exp[i] then
			return false
		end
		i += 1
	end
	return true
end

function _test_is_binary(): i64
	local clean: *const u8 = "hello, world\n"
	if scan.is_binary(clean, _slen(clean)) then return 40 end
	local nul0: *const u8 = "\0abc"
	if not scan.is_binary(nul0, 4) then return 41 end
	if scan.is_binary(clean, 0) then return 42 end
	if scan.is_binary(nil, 0) then return 43 end
	if scan.is_binary(nil, 100) then return 44 end

	local buf: [9000]u8
	for i in 0 ..< 9000 do
		buf[i] = 65
	end
	if scan.is_binary(&buf[0], 9000) then return 45 end
	buf[4096] = 0
	if not scan.is_binary(&buf[0], 9000) then return 46 end
	buf[4096] = 65
	buf[8191] = 0
	if not scan.is_binary(&buf[0], 8192) then return 47 end
	buf[8191] = 65
	buf[8192] = 0
	if scan.is_binary(&buf[0], 9000) then return 48 end
	return 0
end

function _test_python(): i64
	local src: *const u8 = "class Greeter:\n    def greet(self):\n        pass\n    async def reset(self):\n        pass\n# comment def fake():\n\"\"\"def fake():\"\"\"\ndef top_level():\n    pass\nasync def top_async():\n    pass\n"
	local syms: [16]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_PYTHON, &syms[0], 16)
	if n ~= 5 then return 60 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_TYPE, 0, "Greeter") then return 61 end
	if syms[0].parent_len ~= 0 then return 62 end
	if syms[0].line ~= 1 then return 63 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_FUNC, scan.SYM_FLAG_METHOD, "greet") then return 64 end
	if not _parent_ok(src, &syms[0], 1, "Greeter") then return 65 end
	if syms[1].line ~= 2 then return 66 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_FUNC, scan.SYM_FLAG_METHOD, "reset") then return 67 end
	if not _parent_ok(src, &syms[0], 2, "Greeter") then return 68 end
	if not _sym_ok(src, &syms[0], 3, scan.SYM_FUNC, 0, "top_level") then return 69 end
	if syms[3].parent_len ~= 0 then return 70 end
	if syms[3].line ~= 8 then return 71 end
	if not _sym_ok(src, &syms[0], 4, scan.SYM_FUNC, 0, "top_async") then return 72 end
	if syms[4].line ~= 10 then return 73 end
	return 0
end

function _test_rust(): i64
	local src: *const u8 = "pub fn add(a: i32, b: i32) -> i32 {\n    return a + b;\n}\nasync fn fetch() {\n}\nstruct Point {\n}\nenum Color {\n}\ntrait Draw {\n}\nimpl Point {\n    fn norm(&self) -> i32 {\n        0\n    }\n}\n/* outer\n   /* nested\n   fn fake() {}\n   */\n   fn still_fake() {}\n*/\npub async fn exported_async() {}\n"
	local syms: [16]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_RUST, &syms[0], 16)
	if n ~= 7 then return 80 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "add") then return 81 end
	if syms[0].line ~= 1 then return 82 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_FUNC, 0, "fetch") then return 83 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_TYPE, 0, "Point") then return 84 end
	if not _sym_ok(src, &syms[0], 3, scan.SYM_TYPE, 0, "Color") then return 85 end
	if not _sym_ok(src, &syms[0], 4, scan.SYM_TYPE, 0, "Draw") then return 86 end
	if not _sym_ok(src, &syms[0], 5, scan.SYM_FUNC, scan.SYM_FLAG_METHOD, "norm") then return 87 end
	if not _parent_ok(src, &syms[0], 5, "Point") then return 88 end
	if syms[5].line ~= 13 then return 89 end
	if not _sym_ok(src, &syms[0], 6, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "exported_async") then return 90 end
	if syms[6].line ~= 23 then return 91 end
	return 0
end

function _test_go(): i64
	local src: *const u8 = "package main\n\nfunc Foo() {\n}\n\nfunc (s *Server) Handle() {\n}\n\ntype Config struct {\n    X int\n}\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_GO, &syms[0], 8)
	if n ~= 3 then return 100 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "Foo") then return 101 end
	if syms[0].line ~= 3 then return 102 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_FUNC, scan.SYM_FLAG_METHOD | scan.SYM_FLAG_EXPORT, "Handle") then return 103 end
	if not _parent_ok(src, &syms[0], 1, "Server") then return 104 end
	if syms[1].line ~= 6 then return 105 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_TYPE, scan.SYM_FLAG_EXPORT, "Config") then return 106 end
	if syms[2].line ~= 9 then return 107 end
	return 0
end

function _test_js_ts(): i64
	local src: *const u8 = "export async function fetchData(url) {\n}\n\nexport class Store {\n}\n\nexport interface Item {\n    id: number\n}\n\nexport const handler = (x) => x + 1\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_JS_TS, &syms[0], 8)
	if n ~= 4 then return 110 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "fetchData") then return 111 end
	if syms[0].line ~= 1 then return 112 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_TYPE, scan.SYM_FLAG_EXPORT, "Store") then return 113 end
	if syms[1].line ~= 4 then return 114 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_TYPE, scan.SYM_FLAG_EXPORT, "Item") then return 115 end
	if not _sym_ok(src, &syms[0], 3, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "handler") then return 116 end
	if syms[3].line ~= 11 then return 117 end
	return 0
end

function _test_c_cpp(): i64
	local src: *const u8 = "#define MAX(a,b) ((a) > (b) ? (a) : (b))\n\nstruct Node {\n    int value;\n};\n\nint compute(int x) {\n    return x + 1;\n}\n\nif (x) {\n    return 0;\n}\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_C_CPP, &syms[0], 8)
	if n ~= 3 then return 120 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_CONST, 0, "MAX") then return 121 end
	if syms[0].line ~= 1 then return 122 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_TYPE, 0, "Node") then return 123 end
	if syms[1].line ~= 3 then return 124 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_FUNC, 0, "compute") then return 125 end
	if syms[2].line ~= 7 then return 126 end
	return 0
end

function _test_hydro(): i64
	local src: *const u8 = "export function foo(): u32\n    return 1\nend\n\nfunction _bar(): u32\n    return 2\nend\n\nexport struct Baz\n    x: u32\nend\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_HYDRO, &syms[0], 8)
	if n ~= 3 then return 130 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "foo") then return 131 end
	if syms[0].line ~= 1 then return 132 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_FUNC, 0, "_bar") then return 133 end
	if syms[1].line ~= 5 then return 134 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_TYPE, scan.SYM_FLAG_EXPORT, "Baz") then return 135 end
	if syms[2].line ~= 9 then return 136 end
	return 0
end

function _test_sapphire(): i64
	local src: *const u8 = "export fn foo()\n    ret\nend\n\nfn helper()\n    ret\nend\n\nstruct Bar\n    x: u32\nend\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_SAPPHIRE, &syms[0], 8)
	if n ~= 3 then return 140 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "foo") then return 141 end
	if syms[0].line ~= 1 then return 142 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_FUNC, 0, "helper") then return 143 end
	if syms[1].line ~= 5 then return 144 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_TYPE, 0, "Bar") then return 145 end
	if syms[2].line ~= 9 then return 146 end
	return 0
end

function _test_markdown(): i64
	local src: *const u8 = "# Title\n\n## Section\n\n```python\n# not heading\n```\n\n# Another Heading\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_MARKDOWN, &syms[0], 8)
	if n ~= 3 then return 150 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_HEADING, 0, "Title") then return 151 end
	if syms[0].line ~= 1 then return 152 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_HEADING, 0, "Section") then return 153 end
	if syms[1].line ~= 3 then return 154 end
	if not _sym_ok(src, &syms[0], 2, scan.SYM_HEADING, 0, "Another Heading") then return 155 end
	if syms[2].line ~= 9 then return 156 end
	return 0
end

function _test_shell(): i64
	local src: *const u8 = "#!/usr/bin/env bash\n\nfunction deploy {\n    echo ok\n}\n\nbuild_all() {\n    echo all\n}\n"
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, _slen(src), scan.LANG_SHELL, &syms[0], 8)
	if n ~= 2 then return 160 end
	if not _sym_ok(src, &syms[0], 0, scan.SYM_FUNC, 0, "deploy") then return 161 end
	if syms[0].line ~= 3 then return 162 end
	if not _sym_ok(src, &syms[0], 1, scan.SYM_FUNC, 0, "build_all") then return 163 end
	if syms[1].line ~= 7 then return 164 end
	return 0
end

function _test_negative(): i64
	local src: *const u8 = "def a():\n    pass\ndef b():\n    pass\ndef c():\n    pass\n"
	local len: usize = _slen(src)
	local syms: [8]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, len, scan.LANG_PYTHON, &syms[0], 8)
	if n ~= 3 then return 170 end

	local c0: usize = scan.scan_symbols(src, len, scan.LANG_PYTHON, nil, 0)
	if c0 ~= 3 then return 171 end

	local tsyms: [2]scan.CodeSymbol
	local nt: usize = scan.scan_symbols(src, len, scan.LANG_PYTHON, &tsyms[0], 2)
	if nt ~= 3 then return 172 end
	if not _sym_ok(src, &tsyms[0], 0, scan.SYM_FUNC, 0, "a") then return 173 end
	if not _sym_ok(src, &tsyms[0], 1, scan.SYM_FUNC, 0, "b") then return 174 end

	local empty: *const u8 = ""
	if scan.scan_symbols(empty, 0, scan.LANG_PYTHON, &syms[0], 8) ~= 0 then return 175 end
	if scan.scan_symbols(nil, 10, scan.LANG_PYTHON, &syms[0], 8) ~= 0 then return 176 end

	local bsrc: *const u8 = "\0def fake():\n"
	if scan.scan_symbols(bsrc, 13, scan.LANG_PYTHON, &syms[0], 8) ~= 0 then return 177 end

	if scan.scan_symbols(src, len, scan.LANG_UNKNOWN, &syms[0], 8) ~= 0 then return 178 end
	if scan.scan_symbols(src, len, 99, &syms[0], 8) ~= 0 then return 179 end
	return 0
end

function _test_format(): i64
	local src: *const u8 = "def run():\n    pass\ndef run():\n    pass\nclass Widget:\n    def render(self):\n        pass\n"
	local slen: usize = _slen(src)
	local syms: [16]scan.CodeSymbol
	local n: usize = scan.scan_symbols(src, slen, scan.LANG_PYTHON, &syms[0], 16)
	if n ~= 4 then return 180 end

	local dst: [64]u8
	for i in 0 ..< 64 do
		dst[i] = 0x7f
	end
	local w: usize = scan.format_compact_summary(src, slen, &syms[0], n, &dst[0], 64)
	if w ~= 26 then return 181 end
	if not _buf_eq(&dst[0], w, "Widget, run, Widget.render") then return 182 end

	for i in 0 ..< 64 do
		dst[i] = 0x7f
	end
	local w2: usize = scan.format_compact_summary(src, slen, &syms[0], n, &dst[0], 13)
	if w2 ~= 11 then return 183 end
	if not _buf_eq(&dst[0], w2, "Widget, run") then return 184 end
	if dst[11] ~= 0x7f then return 185 end

	for i in 0 ..< 64 do
		dst[i] = 0x7f
	end
	local w3: usize = scan.format_compact_summary(src, slen, &syms[0], n, &dst[0], 12)
	if w3 ~= 11 then return 186 end
	if dst[11] ~= 0x7f then return 187 end

	for i in 0 ..< 64 do
		dst[i] = 0x7f
	end
	local w4: usize = scan.format_compact_summary(src, slen, &syms[0], n, &dst[0], 4)
	if w4 ~= 0 then return 188 end
	if dst[0] ~= 0x7f then return 189 end
	if dst[4] ~= 0x7f then return 190 end

	if scan.format_compact_summary(src, slen, &syms[0], n, &dst[0], 0) ~= 0 then return 191 end
	return 0
end

function _test_regressions(): i64
	// 1. Markdown: `# C#` keeps `C#`, and ```inline``` does not swallow `# Next`
	local md_src: *const u8 = "# C#\n```inline```\n# Next\n"
	local md_syms: [8]scan.CodeSymbol
	local md_n: usize = scan.scan_symbols(md_src, _slen(md_src), scan.LANG_MARKDOWN, &md_syms[0], 8)
	if md_n ~= 2 then return 200 end
	if not _sym_ok(md_src, &md_syms[0], 0, scan.SYM_HEADING, 0, "C#") then return 201 end
	if not _sym_ok(md_src, &md_syms[0], 1, scan.SYM_HEADING, 0, "Next") then return 202 end

	// 2. C++: `enum class Color { Red };` emits `Color` (SYM_TYPE)
	local cpp_src: *const u8 = "enum class Color { Red };\nenum struct Mode : int { A };\n"
	local cpp_syms: [8]scan.CodeSymbol
	local cpp_n: usize = scan.scan_symbols(cpp_src, _slen(cpp_src), scan.LANG_C_CPP, &cpp_syms[0], 8)
	if cpp_n ~= 2 then return 203 end
	if not _sym_ok(cpp_src, &cpp_syms[0], 0, scan.SYM_TYPE, 0, "Color") then return 204 end
	if not _sym_ok(cpp_src, &cpp_syms[0], 1, scan.SYM_TYPE, 0, "Mode") then return 205 end

	// 3. JS/TS: `export const url = "a => b"` does NOT emit SYM_FUNC; class methods emit SYM_FLAG_METHOD + parent
	local js_src: *const u8 = "export const url = \"a => b\"\nexport class Store {\n    handle(x) {\n        if (x) {\n        }\n    }\n    async static load() {\n    }\n}\n"
	local js_syms: [8]scan.CodeSymbol
	local js_n: usize = scan.scan_symbols(js_src, _slen(js_src), scan.LANG_JS_TS, &js_syms[0], 8)
	if js_n ~= 3 then return 206 end
	if not _sym_ok(js_src, &js_syms[0], 0, scan.SYM_TYPE, scan.SYM_FLAG_EXPORT, "Store") then return 207 end
	if not _sym_ok(js_src, &js_syms[0], 1, scan.SYM_FUNC, scan.SYM_FLAG_METHOD, "handle") then return 208 end
	if not _parent_ok(js_src, &js_syms[0], 1, "Store") then return 209 end
	if not _sym_ok(js_src, &js_syms[0], 2, scan.SYM_FUNC, scan.SYM_FLAG_METHOD, "load") then return 210 end
	if not _parent_ok(js_src, &js_syms[0], 2, "Store") then return 211 end

	// 4. Sapphire: `/*\nfn fake()\n*/\nfn real()` emits only `real`
	local sap_src: *const u8 = "/*\nfn fake()\n*/\nfn real()\n    ret\nend\n"
	local sap_syms: [8]scan.CodeSymbol
	local sap_n: usize = scan.scan_symbols(sap_src, _slen(sap_src), scan.LANG_SAPPHIRE, &sap_syms[0], 8)
	if sap_n ~= 1 then return 212 end
	if not _sym_ok(sap_src, &sap_syms[0], 0, scan.SYM_FUNC, 0, "real") then return 213 end

	// 5. Go: raw backtick string does NOT emit `fake`
	local go_src: *const u8 = "package p\nconst s = `\nfunc fake() {}\n`\nfunc Real() {}\n"
	local go_syms: [8]scan.CodeSymbol
	local go_n: usize = scan.scan_symbols(go_src, _slen(go_src), scan.LANG_GO, &go_syms[0], 8)
	if go_n ~= 1 then return 214 end
	if not _sym_ok(go_src, &go_syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_EXPORT, "Real") then return 215 end

	// 6. Rust: `impl Foo { // }` still sets parent = Foo
	local rs_src: *const u8 = "impl Foo { // }\n    fn bar(&self) {}\n}\n"
	local rs_syms: [8]scan.CodeSymbol
	local rs_n: usize = scan.scan_symbols(rs_src, _slen(rs_src), scan.LANG_RUST, &rs_syms[0], 8)
	if rs_n ~= 1 then return 216 end
	if not _sym_ok(rs_src, &rs_syms[0], 0, scan.SYM_FUNC, scan.SYM_FLAG_METHOD, "bar") then return 217 end
	if not _parent_ok(rs_src, &rs_syms[0], 0, "Foo") then return 218 end

	// 7. format_compact_summary deduplicates consecutive `Widget.render` methods
	local dup_src: *const u8 = "class Widget:\n    def render(self):\n        pass\n    def render(self):\n        pass\n"
	local dup_len: usize = _slen(dup_src)
	local dup_syms: [8]scan.CodeSymbol
	local dup_n: usize = scan.scan_symbols(dup_src, dup_len, scan.LANG_PYTHON, &dup_syms[0], 8)
	if dup_n ~= 3 then return 219 end
	local dup_dst: [64]u8
	local dup_w: usize = scan.format_compact_summary(dup_src, dup_len, &dup_syms[0], dup_n, &dup_dst[0], 64)
	if not _buf_eq(&dup_dst[0], dup_w, "Widget, Widget.render") then return 220 end

	return 0
end

export function run_tests(): i64
	// detect_lang: all 9 languages, mixed case, / and \ paths, hidden/no-ext/empty/null.
	local p1: *const u8 = "script.py"
	if scan.detect_lang(p1, _slen(p1)) ~= scan.LANG_PYTHON then return 1 end
	local p2: *const u8 = "dir/Stub.PyI"
	if scan.detect_lang(p2, _slen(p2)) ~= scan.LANG_PYTHON then return 2 end
	local p3: *const u8 = "src\\lib.rs"
	if scan.detect_lang(p3, _slen(p3)) ~= scan.LANG_RUST then return 3 end
	local p4: *const u8 = "cmd\\Server.GO"
	if scan.detect_lang(p4, _slen(p4)) ~= scan.LANG_GO then return 4 end
	local p5: *const u8 = "web\\app.TSX"
	if scan.detect_lang(p5, _slen(p5)) ~= scan.LANG_JS_TS then return 5 end
	local p6: *const u8 = "web/legacy.js"
	if scan.detect_lang(p6, _slen(p6)) ~= scan.LANG_JS_TS then return 6 end
	local p7: *const u8 = "include/Node.Hpp"
	if scan.detect_lang(p7, _slen(p7)) ~= scan.LANG_C_CPP then return 7 end
	local p8: *const u8 = "src/main.c"
	if scan.detect_lang(p8, _slen(p8)) ~= scan.LANG_C_CPP then return 8 end
	local p9: *const u8 = "mod/core.hydro"
	if scan.detect_lang(p9, _slen(p9)) ~= scan.LANG_HYDRO then return 9 end
	local p10: *const u8 = "asm/entry.asm"
	if scan.detect_lang(p10, _slen(p10)) ~= scan.LANG_SAPPHIRE then return 10 end
	local p11: *const u8 = "asm/entry.S"
	if scan.detect_lang(p11, _slen(p11)) ~= scan.LANG_SAPPHIRE then return 11 end
	local p12: *const u8 = "docs/README.MD"
	if scan.detect_lang(p12, _slen(p12)) ~= scan.LANG_MARKDOWN then return 12 end
	local p13: *const u8 = "notes/guide.markdown"
	if scan.detect_lang(p13, _slen(p13)) ~= scan.LANG_MARKDOWN then return 13 end
	local p14: *const u8 = "scripts/deploy.BASH"
	if scan.detect_lang(p14, _slen(p14)) ~= scan.LANG_SHELL then return 14 end
	local p15: *const u8 = ".gitignore"
	if scan.detect_lang(p15, _slen(p15)) ~= scan.LANG_UNKNOWN then return 15 end
	local p16: *const u8 = "dir.with.dots/Makefile"
	if scan.detect_lang(p16, _slen(p16)) ~= scan.LANG_UNKNOWN then return 16 end
	local p17: *const u8 = "noext"
	if scan.detect_lang(p17, _slen(p17)) ~= scan.LANG_UNKNOWN then return 17 end
	local p18: *const u8 = ""
	if scan.detect_lang(p18, _slen(p18)) ~= scan.LANG_UNKNOWN then return 18 end
	local p19: *const u8 = "trailing."
	if scan.detect_lang(p19, _slen(p19)) ~= scan.LANG_UNKNOWN then return 19 end
	if scan.detect_lang(nil, 0) ~= scan.LANG_UNKNOWN then return 20 end
	if scan.detect_lang(nil, 5) ~= scan.LANG_UNKNOWN then return 21 end

	local rc: i64 = _test_is_binary()
	if rc ~= 0 then return rc end
	rc = _test_python()
	if rc ~= 0 then return rc end
	rc = _test_rust()
	if rc ~= 0 then return rc end
	rc = _test_go()
	if rc ~= 0 then return rc end
	rc = _test_js_ts()
	if rc ~= 0 then return rc end
	rc = _test_c_cpp()
	if rc ~= 0 then return rc end
	rc = _test_hydro()
	if rc ~= 0 then return rc end
	rc = _test_sapphire()
	if rc ~= 0 then return rc end
	rc = _test_markdown()
	if rc ~= 0 then return rc end
	rc = _test_shell()
	if rc ~= 0 then return rc end
	rc = _test_negative()
	if rc ~= 0 then return rc end
	rc = _test_format()
	if rc ~= 0 then return rc end
	rc = _test_regressions()
	if rc ~= 0 then return rc end
	return 0
end

end
HYDRO

"$HYDRO" compile -t sysv_x64 "$TMP/code_scan_test.hydro" -o "$TMP/cs_x64.asm"
"$HYDRO" compile -t aapcs64 "$TMP/code_scan_test.hydro" -o "$TMP/cs_a64.asm"

gen_driver() {
	local mod_path="$1" out_path="$2"
	cat > "$out_path" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/parse/code_scan.hydro" as scan
import "$mod_path" as harness

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_exit_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke harness.run_tests
		a0 := r0
		invoke _exit_code
	end

emit scan.text
emit harness.text
emit harness.rodata

_text_end:
align 4096
_mem_end:
EOF
}

gen_driver "$TMP/cs_x64.asm" "$TMP/driver_x64.asm"
gen_driver "$TMP/cs_a64.asm" "$TMP/driver_a64.asm"

"$SAPPHIRE" build --target sysv_x64 "$TMP/driver_x64.asm" -o "$TMP/code_scan_x64"
chmod +x "$TMP/code_scan_x64"
set +e
run_x64 "$TMP/code_scan_x64"
rc_x64=$?
set -e
if [ "$rc_x64" -ne 0 ]; then
	echo "FAIL: sysv_x64 runtime harness returned $rc_x64"
	exit 1
fi
echo "PASS: sysv_x64 runtime (detect_lang, is_binary, all 9 scanners, edge cases, format_compact_summary)."

"$SAPPHIRE" build --target aapcs64 "$TMP/driver_a64.asm" -o "$TMP/code_scan_a64"
chmod +x "$TMP/code_scan_a64"
set +e
run_a64 "$TMP/code_scan_a64"
rc_a64=$?
set -e
if [ "$rc_a64" -ne 0 ]; then
	echo "FAIL: aapcs64 runtime harness returned $rc_a64"
	exit 1
fi
echo "PASS: aapcs64 runtime (detect_lang, is_binary, all 9 scanners, edge cases, format_compact_summary)."

echo "ALL TESTS PASSED: tests/test_std_code_scan.sh"
