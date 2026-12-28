#!/usr/bin/env bash
# tests/test_std_ds_cow_trie_mcp.sh — Dual-Arch (sysv_x64 + aapcs64) verification of
# std/ds/cow_trie and std/net/mcp
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_ds_cow_trie_mcp.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import & Layer 1 Freestanding Checks ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/ds/cow_trie.hydro" as trie
import "std/net/mcp.hydro" as mcp
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt"
		exit 1
	fi
done
for f in std/ds/cow_trie.hydro std/net/mcp.hydro; do
	if sed 's|//.*||' "$ROOT/$f" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $f contains syscall (must be Layer 1 freestanding)"
		exit 1
	fi
done
echo "PASS: 0-byte import & Layer 1 freestanding verified."

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Proofs ==="
for f in std/ds/cow_trie.hydro std/net/mcp.hydro; do
	"$KY" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$f"
done

echo "=== 3. Dual-Arch Runtime Verification (cow_trie persistent snapshots + diff, mcp framing + JSON-RPC) ==="
cat > "$TMP/test_w4b2.hydro" <<'EOF'
import "std/ds/cow_trie.hydro" as trie
import "std/net/mcp.hydro" as mcp

region text

function _eq(a: *const u8, b: *const u8, n: u64): bool
	for i in 0 ..< n do if a[i] ~= b[i] then return false end end
	return true
end

export function run_tests(): i64
	// --- 1. cow_trie: persistent immutable snapshots, overwrite, remove, sorted collect, O(delta) diff ---
	local slab: [512]trie.TrieNode
	local pool: trie.TriePool
	if trie.pool_init(&pool, &slab[0], 512) ~= trie.OK then return 1 end
	if trie.pool_capacity(&pool) ~= 512 or trie.pool_used(&pool) ~= 0 then return 2 end

	// Build snapshot v1 with 16 keys (including high-bit collisions & sparse 64-bit keys)
	local r1: u32 = 0
	for i in 0 ..< 16 do
		local k: u64 = (i as u64) * 0x100000001 + 7
		local nr: i64 = trie.set(&pool, r1, k, (i as u64) * 100 + 1)
		if nr <= 0 then return 3 end
		r1 = nr as u32
	end
	if trie.count(&pool, r1) ~= 16 then return 4 end

	// Snapshot v2 forks from v1: update key[3], delete key[5], add key 999999
	local k3: u64 = 3 * 0x100000001 + 7
	local k5: u64 = 5 * 0x100000001 + 7
	local r2a: i64 = trie.set(&pool, r1, k3, 7777)
	if r2a <= 0 then return 5 end
	local r2b: i64 = trie.remove(&pool, r2a as u32, k5)
	if r2b <= 0 then return 6 end
	local r2c: i64 = trie.set(&pool, r2b as u32, 999999, 4242)
	if r2c <= 0 then return 7 end
	local r2: u32 = r2c as u32

	// Verify v1 is COMPLETELY UNMUTATED!
	local v: u64 = 0
	if trie.count(&pool, r1) ~= 16 then return 8 end
	if trie.get(&pool, r1, k3, &v) ~= trie.OK or v ~= 301 then return 9 end
	if trie.get(&pool, r1, k5, &v) ~= trie.OK or v ~= 501 then return 10 end
	if trie.get(&pool, r1, 999999, &v) ~= trie.ERR_NOTFOUND then return 11 end

	// Verify v2 sees all 3 mutations
	if trie.count(&pool, r2) ~= 16 then return 12 end
	if trie.get(&pool, r2, k3, &v) ~= trie.OK or v ~= 7777 then return 13 end
	if trie.get(&pool, r2, k5, &v) ~= trie.ERR_NOTFOUND then return 14 end
	if trie.get(&pool, r2, 999999, &v) ~= trie.OK or v ~= 4242 then return 15 end

	// Verify collect emits keys in strictly ascending order
	local ck: [32]u64; local cv: [32]u64
	local io: trie.IterOut
	io.keys = &ck[0]; io.vals = &cv[0]; io.cap = 32
	local cn: i64 = trie.collect(&pool, r1, &io)
	if cn ~= 16 then return 16 end
	for i in 1 ..< 16 do
		if ck[i] <= ck[i - 1] then return 17 end
	end

	// Verify structural-sharing diff between r1 and r2 finds EXACTLY 3 changed keys!
	local dk: [16]u64
	local dio: trie.IterOut
	dio.keys = &dk[0]; dio.vals = 0 as *u64; dio.cap = 16
	local dn: i64 = trie.diff_keys(&pool, r1, r2, &dio)
	if dn ~= 3 then return 18 end

	// --- 2. mcp: bidirectional LSP Content-Length + NDJSON framing & JSON-RPC 2.0 / MCP codecs ---
	local req_buf: [512]u8
	local rd: mcp.RequestDesc
	rd.id_kind = mcp.ID_INT; rd.id_int = 42
	rd.method = "tools/call"; rd.method_len = 10
	rd.params_json = "{\"name\":\"box\"}"; rd.params_len = 14
	local rlen: i64 = mcp.encode_request(&rd, &req_buf[0], 512)
	if rlen <= 20 then return 20 end

	// Wrap in LSP Content-Length frame and decode back
	local frame_buf: [600]u8
	local flen: i64 = mcp.frame_lsp_encode(&req_buf[0], rlen as u64, &frame_buf[0], 600)
	if flen <= rlen then return 21 end
	local fv: mcp.FrameView
	// Partial frame must return ERR_INCOMPLETE
	if mcp.frame_lsp_decode(&frame_buf[0], (flen as u64) - 2, &fv) ~= mcp.ERR_INCOMPLETE then return 22 end
	// Full frame decodes exact body
	if mcp.frame_lsp_decode(&frame_buf[0], flen as u64, &fv) ~= mcp.OK then return 23 end
	if fv.body_len ~= (rlen as u64) or fv.consumed ~= (flen as u64) then return 24 end

	// Decode JSON-RPC request from unframed body
	local msg: mcp.RpcMessage
	if mcp.decode_message(&frame_buf[fv.body_off], fv.body_len, &msg) ~= mcp.OK then return 25 end
	if msg.kind ~= mcp.REQUEST or msg.id_kind ~= mcp.ID_INT or msg.id_int ~= 42 then return 26 end
	if msg.method.len ~= 10 or not _eq(&frame_buf[fv.body_off + msg.method.off], "tools/call", 10) then return 27 end
	if msg.params.len ~= 14 then return 28 end

	// Encode MCP tool text result with quotes/newlines/escapes -> wrap in NDJSON -> decode back
	local tr_buf: [512]u8
	local td: mcp.ToolTextDesc
	td.id_kind = mcp.ID_STRING; td.id_str = "req-7"; td.id_str_len = 5
	td.is_error = 0
	td.text = "ok\n\"hi\""; td.text_len = 7
	local trlen: i64 = mcp.encode_tool_text_result(&td, &tr_buf[0], 512)
	if trlen <= 30 then return 29 end

	local nd_buf: [600]u8
	local ndlen: i64 = mcp.frame_ndjson_encode(&tr_buf[0], trlen as u64, &nd_buf[0], 600)
	if ndlen ~= trlen + 1 then return 30 end
	if mcp.frame_ndjson_decode(&nd_buf[0], ndlen as u64, &fv) ~= mcp.OK then return 31 end
	if fv.body_len ~= (trlen as u64) then return 32 end
	if mcp.decode_message(&nd_buf[fv.body_off], fv.body_len, &msg) ~= mcp.OK then return 33 end
	if msg.kind ~= mcp.RESULT or msg.id_kind ~= mcp.ID_STRING or msg.id_str.len ~= 5 then return 34 end

	// Encode JSON-RPC error -> decode back
	local err_buf: [256]u8
	local ed: mcp.ErrorDesc
	ed.id_kind = mcp.ID_INT; ed.id_int = -99
	ed.code = -32601
	ed.msg = "method not found"; ed.msg_len = 16
	local elen: i64 = mcp.encode_error(&ed, &err_buf[0], 256)
	if elen <= 20 then return 35 end
	if mcp.decode_message(&err_buf[0], elen as u64, &msg) ~= mcp.OK then return 36 end
	if msg.kind ~= mcp.ERROR or msg.id_int ~= -99 or msg.error_code ~= -32601 or msg.error_msg.len ~= 16 then return 37 end

	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_w4b2.hydro" -o "$TMP/test_w4b2.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/ds/cow_trie.hydro" as trie
import "std/net/mcp.hydro" as mcp
import "$TMP/test_w4b2.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		invoke tv.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit trie.text
emit mcp.text
emit tv.text

emit mcp.rodata
emit tv.rodata

align 4096
text_end:
mem_end = text_end + 0x1000
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm"
"$KY" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_x64"
"$KY" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_a64"
chmod +x "$TMP/t_x64" "$TMP/t_a64"
run_x64 "$TMP/t_x64"
run_a64 "$TMP/t_a64"
echo "PASS: test_std_ds_cow_trie_mcp (sysv_x64 & aapcs64)"
