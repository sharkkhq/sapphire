# tests/defogger/common.sh — Shared harness helpers for tests/defogger/*.sh
# Sourced by every test script to guarantee:
#   1. Clear "FAIL: <script>:<line>: ..." diagnostics on any unexpected non-zero exit under set -e
#   2. Collision-free TCP loopback port allocation strictly below Linux's ephemeral port range
#   3. Listener readiness waits that verify the target process is still alive

set -Eeuo pipefail

_kdb_on_err() {
    local ps=("${PIPESTATUS[@]}")
    local rc=0
    local st
    for st in "${ps[@]}"; do
        if [ "$st" -ne 0 ]; then rc="$st"; break; fi
    done
    [ "$rc" -ne 0 ] || rc=1
    # Only report when errexit is active (ignore intentional set +e probes)
    [[ $- == *e* ]] || return 0
    local line="${BASH_LINENO[0]:-?}"
    local src="${BASH_SOURCE[1]:-$0}"
    local cmd="${BASH_COMMAND:-?}"
    echo "FAIL: ${src}:${line}: command exited ${rc} (pipestatus=${ps[*]}): ${cmd}" >&2
}
trap '_kdb_on_err' ERR

# kdb_assert_grep <text> <pattern> [label] [grep_opts...]
# Asserts that <text> matches <pattern>; on mismatch prints expected pattern + captured output and exits 1.
kdb_assert_grep() {
    local text="$1"
    local pat="$2"
    local label="${3:-pattern match}"
    shift $(( $# >= 3 ? 3 : 2 ))
    # grep -q can close a pipe early and make a successful match fail under
    # pipefail when the producer receives SIGPIPE.
    if ! grep -q "$@" -- "$pat" <<< "$text"; then
        echo "FAIL: ${label}: output did not match /${pat}/" >&2
        echo "--- captured output ---" >&2
        printf '%s\n' "$text" >&2
        echo "--- end captured output ---" >&2
        exit 1
    fi
}

# kdb_assert_grep_file <file> <pattern> [label] [grep_opts...]
kdb_assert_grep_file() {
    local file="$1"
    local pat="$2"
    local label="${3:-file match ($file)}"
    shift $(( $# >= 3 ? 3 : 2 ))
    if ! grep -q "$@" -- "$pat" "$file"; then
        echo "FAIL: ${label}: $file did not match /${pat}/" >&2
        echo "--- captured file ($file) ---" >&2
        cat "$file" >&2 || true
        echo "--- end captured file ---" >&2
        exit 1
    fi
}

# kdb_alloc_ports <count>
# Prints <count> distinct, currently unbound TCP loopback ports strictly below
# /proc/sys/net/ipv4/ip_local_port_range (default 32768), separated by spaces.
kdb_alloc_ports() {
    local count="${1:-1}"
    python3 - "$count" "$$" <<'PY'
import os, socket, sys

count = int(sys.argv[1])
seed = int(sys.argv[2])

ephem_lo = 32768
try:
    with open("/proc/sys/net/ipv4/ip_local_port_range") as f:
        ephem_lo = int(f.read().split()[0])
except OSError:
    pass

lo = 18000
hi = min(ephem_lo - 1, 31999)
span = hi - lo + 1
if span < count:
    sys.stderr.write(f"FAIL: kdb_alloc_ports: insufficient port range {lo}..{hi}\n")
    sys.exit(1)

used = set()
for proc_path in ("/proc/net/tcp", "/proc/net/tcp6"):
    try:
        with open(proc_path) as f:
            next(f, None)
            for line in f:
                parts = line.split()
                if len(parts) >= 2 and ":" in parts[1]:
                    used.add(int(parts[1].rsplit(":", 1)[1], 16))
    except OSError:
        pass

start = lo + ((seed * 131) % span)
ports = []
held = []
try:
    for off in range(span):
        p = lo + ((start - lo + off) % span)
        if p in used:
            continue
        s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            s.bind(("127.0.0.1", p))
            ports.append(p)
            held.append(s)
            if len(ports) == count:
                break
        except OSError:
            s.close()
finally:
    for s in held:
        s.close()

if len(ports) < count:
    sys.stderr.write(f"FAIL: kdb_alloc_ports: could not allocate {count} free ports in {lo}..{hi}\n")
    sys.exit(1)

print(" ".join(str(p) for p in ports))
PY
}

# kdb_wait_for_listen <port> [pid]
# Waits for a TCP LISTEN socket on <port>; if [pid] is provided, fails immediately if the process exits.
kdb_wait_for_listen() {
    local port="$1"
    local pid="${2:-}"
    local port_hex
    port_hex="$(printf '%04X' "$port")"
    for _ in $(seq 1 100); do
        if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
            echo "FAIL: process $pid exited before listening on TCP port $port" >&2
            return 1
        fi
        if grep -q ":${port_hex} 00000000:0000 0A" /proc/net/tcp 2>/dev/null || \
           grep -q ":${port_hex} 00000000000000000000000000000000:0000 0A" /proc/net/tcp6 2>/dev/null; then
            return 0
        fi
        sleep 0.05
    done
    echo "FAIL: timed out waiting for TCP listener on port $port" >&2
    return 1
}
