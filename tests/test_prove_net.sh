#!/usr/bin/env bash
# Milestone FV-S3 — Mathematically Proved Networking, TLS, X.509 & HTTP/QUIC
#
# Runs all `sapphire prove` jobs in parallel across BOTH sysv_x64 and aapcs64
# (plus explicit x86-64 machine-code proofs for QUIC packet-number helpers),
# asserting exact proven counts and 0 violated / 0 unproven / 0 bounded, then
# runs the networking / X.509 / TLS regression suites.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_prove_net.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

declare -a JOB_NAME=() JOB_PER=() JOB_NSUM=() JOB_CMD=()

mkcmd() {
	local cmd="" arg
	for arg in "$@"; do
		printf -v cmd '%s%q ' "$cmd" "$arg"
	done
	printf '%s' "$cmd"
}

add_job() {
	local name="$1" per="$2" nsum="$3"
	shift 3
	JOB_NAME+=("$name")
	JOB_PER+=("$per")
	JOB_NSUM+=("$nsum")
	JOB_CMD+=("$(mkcmd "$@")")
}

prove_both() { # name per nsum flags... file sym
	local name="$1" per="$2" nsum="$3"
	shift 3
	local args=("$@")
	local n=${#args[@]}
	local file="${args[$((n - 2))]}"
	local sym="${args[$((n - 1))]}"
	local flags=("${args[@]:0:$((n - 2))}")
	add_job "$name" "$per" "$nsum" "$SAP" prove "${flags[@]}" \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$file"
}

# ============================================================================
# 1. Hand-written std/net & std/crypto/x509 formal proofs
# ============================================================================
TLS13_REC="$ROOT/std/net/tls13_record.hydro"
TLS13="$ROOT/std/net/tls13.hydro"
X509="$ROOT/std/crypto/x509.hydro"
HTTP="$ROOT/std/net/http.hydro"
CHUNKED="$ROOT/std/net/http_chunked.hydro"
URL="$ROOT/std/net/url.hydro"

# tls13_build_nonce: check-mem + check-ct + exact XOR postcondition, then
# cross-ABI equiv and optimizer translation validation (acyclic machine code).
prove_both tls13_build_nonce_provecmemct 1 2 --check-mem --check-ct "$TLS13_REC" tls13_build_nonce
add_job tls13_build_nonce_equiv 1 1 "$SAP" prove --equiv \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only tls13_build_nonce "$TLS13_REC"
add_job tls13_build_nonce_optequiv 2 1 "$SAP" prove --opt-equiv safe \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only tls13_build_nonce "$TLS13_REC"

# tls13_ct_eq: Finished MAC / session-id compare (constant-time + memory-safe).
prove_both tls13_ct_eq_ctmem 1 2 --check-mem --check-ct "$TLS13" tls13_ct_eq
prove_both tls13_build_cv_input_mem 1 2 --check-mem "$TLS13" tls13_build_cv_input
prove_both read_pending_mem 1 2 --check-mem "$TLS13" read_pending

# X.509 matching / DNS validation (inductive loop invariants + mem bounds).
for sym in x509_memeq x509_case_eq x509_valid_dns x509_dns_match; do
	prove_both "x509_${sym}_mem" 1 2 --check-mem "$X509" "$sym"
done

# HTTP parsing / WebSocket upgrade / loopback validation.
for sym in _http_ieq parse_ipv4 is_loopback_host build_ws_upgrade; do
	prove_both "http_${sym}_mem" 1 2 --check-mem "$HTTP" "$sym"
done

# HTTP chunked init: memory-safety + cross-ABI + optimizer equiv.
prove_both chunked_init_mem 1 2 --check-mem "$CHUNKED" init
add_job chunked_init_equiv 1 1 "$SAP" prove --equiv \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only init "$CHUNKED"
add_job chunked_init_optequiv 2 1 "$SAP" prove --opt-equiv safe \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only init "$CHUNKED"

# URL percent codecs: formal reads/writes + inductive termination + mem bounds.
for sym in percent_decode percent_encode; do
	prove_both "url_${sym}_mem" 1 2 --check-mem "$URL" "$sym"
done

# ============================================================================
# 2. Hydro-generated protocol modules proof over emitted machine code
# ============================================================================
TLS12="$ROOT/std/net/tls12.hydro"
QUIC="$ROOT/std/net/quic.hydro"
HPACK="$ROOT/std/net/hpack.hydro"
QPACK="$ROOT/std/net/qpack.hydro"
HTTP2="$ROOT/std/net/http2.hydro"
HTTP3="$ROOT/std/net/http3.hydro"
HTTP_UTIL="$ROOT/std/net/http_util.hydro"

# TLS 1.2 Finished verify_data compare: constant-time on x86-64 AND AArch64.
prove_both tls12_ct_eq_ct 1 2 --check-ct "$TLS12" _ct_eq

# TLS 1.2 acyclic wire/suite helpers: functional arith + cross-ABI + opt-equiv.
for sym in _rd_be16 _rd_be24 _rd_be32 _wr_be16 _wr_be24 _wr_be32 _wr_be64 \
	_suite_supported _suite_is_chacha _suite_is_sha384 _suite_is_ecdsa; do
	prove_both "tls12_arith_${sym}" 1 2 --check-arith "$TLS12" "$sym"
done
for sym in _rd_be16 _rd_be24 _suite_supported _suite_is_chacha \
	_suite_is_sha384 _suite_is_ecdsa; do
	add_job "tls12_equiv_${sym}" 1 1 "$SAP" prove --equiv \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$TLS12"
done
for sym in _rd_be16 _rd_be24 _rd_be32 _wr_be24 _wr_be32 \
	_suite_supported _suite_is_chacha _suite_is_sha384 _suite_is_ecdsa; do
	add_job "tls12_optequiv_${sym}" 2 1 "$SAP" prove --opt-equiv safe \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$TLS12"
done

# QUIC: _build_nonce constant-time; varints arith + cross-ABI + opt-equiv.
# pn_decode / _record_rx_pn are proven over x86-64 machine code (AArch64
# verification of hydro variable-shift lslv is currently unmodeled).
prove_both quic_build_nonce_ct 1 2 --check-ct "$QUIC" _build_nonce
for sym in varint_encode _varint_len; do
	prove_both "quic_arith_${sym}" 1 2 --check-arith "$QUIC" "$sym"
	add_job "quic_equiv_${sym}" 1 1 "$SAP" prove --equiv \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$QUIC"
done
add_job quic_optequiv_varint_len 2 1 "$SAP" prove --opt-equiv safe \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only _varint_len "$QUIC"
for sym in pn_decode _record_rx_pn; do
	add_job "quic_x64_arith_${sym}" 1 1 "$SAP" prove --check-arith \
		--target sysv_x64 --check-unemitted --std-pin \
		--only "$sym" "$QUIC"
done

# HPACK/QPACK table bounds & state helpers (static_get switches emit indirect
# jump tables, so straight-line table helpers are proven).
for sym in table_len table_size table_init table_clear \
	table_set_max_size table_set_protocol_max; do
	prove_both "hpack_arith_${sym}" 1 2 --check-arith "$HPACK" "$sym"
done
for sym in table_len table_size table_init table_clear; do
	add_job "hpack_equiv_${sym}" 1 1 "$SAP" prove --equiv \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HPACK"
	add_job "hpack_optequiv_${sym}" 2 1 "$SAP" prove --opt-equiv safe \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HPACK"
done
# qpack imports hpack, so --only table_len proves both table_len symbols (2).
prove_both qpack_arith_table_len 2 2 --check-arith "$QPACK" table_len
prove_both qpack_arith_table_insert_count 1 2 --check-arith "$QPACK" table_insert_count
add_job qpack_equiv_table_len 2 1 "$SAP" prove --equiv \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only table_len "$QPACK"
add_job qpack_equiv_table_insert_count 1 1 "$SAP" prove --equiv \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only table_insert_count "$QPACK"
add_job qpack_optequiv_table_len 4 1 "$SAP" prove --opt-equiv safe \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only table_len "$QPACK"
add_job qpack_optequiv_table_insert_count 2 1 "$SAP" prove --opt-equiv safe \
	--target sysv_x64,aapcs64 --check-unemitted --std-pin \
	--only table_insert_count "$QPACK"

# HTTP/2 frame & big-endian encoding helpers.
for sym in _read_be16 _read_be24 _read_be32 _write_be16 _write_be32 \
	write_frame_header send_settings send_ping send_goaway \
	send_rst_stream send_settings_ack; do
	prove_both "http2_arith_${sym}" 1 2 --check-arith "$HTTP2" "$sym"
done
for sym in _read_be16 _read_be24; do
	add_job "http2_equiv_${sym}" 1 1 "$SAP" prove --equiv \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HTTP2"
done
for sym in _read_be16 _read_be24 _read_be32 _write_be32; do
	add_job "http2_optequiv_${sym}" 2 1 "$SAP" prove --opt-equiv safe \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HTTP2"
done

# HTTP/3 frame, varint, reserved/prohibited frame helpers.
for sym in _varint_len varint_encode _is_forbidden_h2_frame \
	encode_frame_header decode_frame_header; do
	prove_both "http3_arith_${sym}" 1 2 --check-arith "$HTTP3" "$sym"
done
for sym in _varint_len varint_encode _is_forbidden_h2_frame; do
	add_job "http3_equiv_${sym}" 1 1 "$SAP" prove --equiv \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HTTP3"
done
for sym in _varint_len _is_forbidden_h2_frame; do
	add_job "http3_optequiv_${sym}" 2 1 "$SAP" prove --opt-equiv safe \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HTTP3"
done

# HTTP utility: OWS / ASCII lowering / domain matching.
for sym in _is_ows _to_lower _domain_match; do
	prove_both "http_util_arith_${sym}" 1 2 --check-arith "$HTTP_UTIL" "$sym"
done
for sym in _is_ows _to_lower; do
	add_job "http_util_equiv_${sym}" 1 1 "$SAP" prove --equiv \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HTTP_UTIL"
	add_job "http_util_optequiv_${sym}" 2 1 "$SAP" prove --opt-equiv safe \
		--target sysv_x64,aapcs64 --check-unemitted --std-pin \
		--only "$sym" "$HTTP_UTIL"
done

# ============================================================================
# 3. Run all proof jobs + regression suites in parallel, report + verify.
# ============================================================================
TOTAL_JOBS=${#JOB_NAME[@]}
MAX_PAR="${PROVE_JOBS:-16}"
echo "=== FV-S3 Networking/TLS/X.509/HTTP/QUIC proofs: $TOTAL_JOBS jobs (parallel=$MAX_PAR) ==="

# Launch existing regression suites alongside the proof jobs.
declare -a REG_TESTS=(
	test_std_x509
	test_std_tls13_record
	test_std_tls13_https
	test_std_net_web
	test_std_pki_http1
)
declare -a REG_PIDS=()
for t in "${REG_TESTS[@]}"; do
	(
		cd "$ROOT"
		bash "$ROOT/tests/$t.sh" >"$TMP/$t.log" 2>&1
		printf '%s\n' "$?" >"$TMP/$t.rc"
	) &
	REG_PIDS+=("$!")
done

# Write one runner per job so xargs can drive bounded parallel execution.
for i in "${!JOB_NAME[@]}"; do
	{
		printf 'cd %q\n' "$ROOT"
		printf '{ %s ; } > %q 2>&1\n' "${JOB_CMD[$i]}" "$TMP/job_$i.out"
		printf 'printf "%%s\\n" "$?" > %q\n' "$TMP/job_$i.rc"
	} >"$TMP/runner_$i.sh"
done
seq 0 $((TOTAL_JOBS - 1)) | xargs -P "$MAX_PAR" -I{} bash "$TMP/runner_{}.sh"

PASS=0
FAIL=0
TOTAL_PROVEN=0
for i in "${!JOB_NAME[@]}"; do
	name="${JOB_NAME[$i]}"
	per="${JOB_PER[$i]}"
	nsum="${JOB_NSUM[$i]}"
	log="$TMP/job_$i.out"
	rc=$(cat "$TMP/job_$i.rc" 2>/dev/null || echo 99)

	if [ "$rc" -ne 0 ]; then
		echo "  [FAIL] $name (exit $rc)" >&2
		sed -n '1,20p' "$log" >&2
		FAIL=$((FAIL + 1))
		continue
	fi
	if grep -qE '^\[(VIOLATED|UNPROVEN|BOUNDED )\]' "$log"; then
		echo "  [FAIL] $name (violated/unproven/bounded finding)" >&2
		sed -n '1,20p' "$log" >&2
		FAIL=$((FAIL + 1))
		continue
	fi
	sc=$(grep -cE '^# (prove|equiv|opt-equiv) summary:' "$log" || true)
	if [ "$sc" -ne "$nsum" ]; then
		echo "  [FAIL] $name (expected $nsum summaries, got $sc)" >&2
		sed -n '1,20p' "$log" >&2
		FAIL=$((FAIL + 1))
		continue
	fi
	bad=$(grep -E '^# (prove|equiv|opt-equiv) summary:' "$log" \
		| grep -vE "^# (prove summary: ${per} proven, 0 violated, 0 unproven, 0 bounded(, 0 trusted)?|equiv summary: ${per} proven, 0 violated, 0 unproven(, 0 trusted)?|opt-equiv summary: ${per} proven, 0 violated, 0 unproven(, 0 trusted)?)$" || true)
	if [ -n "$bad" ]; then
		echo "  [FAIL] $name (exact proven/violated/unproven/bounded counts mismatch)" >&2
		echo "$bad" >&2
		FAIL=$((FAIL + 1))
		continue
	fi
	PASS=$((PASS + 1))
	TOTAL_PROVEN=$((TOTAL_PROVEN + per * nsum))
done

echo "=== Proof jobs: $PASS passed, $FAIL failed (proven obligations: $TOTAL_PROVEN) ==="

# ============================================================================
# 4. Existing regression suites (dual-arch functional + crypto/net behavior).
# ============================================================================
echo "=== Existing networking/X.509/TLS regression suites ==="
for pid in "${REG_PIDS[@]}"; do
	wait "$pid" || true
done
for t in "${REG_TESTS[@]}"; do
	rc=$(cat "$TMP/$t.rc" 2>/dev/null || echo 99)
	if [ "$rc" -eq 0 ]; then
		echo "  [PASS] $t"
	else
		echo "  [FAIL] $t (exit $rc)" >&2
		tail -20 "$TMP/$t.log" >&2 || true
		FAIL=$((FAIL + 1))
	fi
done

if [ "$FAIL" -ne 0 ]; then
	echo "=== SUMMARY: $PASS proof jobs passed, $FAIL total failures ===" >&2
	exit 1
fi
echo "=== ALL PASS: $PASS proof jobs (proven obligations: $TOTAL_PROVEN) + 5 regression suites ==="
