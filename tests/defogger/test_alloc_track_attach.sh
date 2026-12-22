#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
TMP="$(mktemp -d "${ROOT}/.defogger-alloc-attach.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
gcc -O0 -g -fno-omit-frame-pointer -fno-pie -no-pie "${ROOT}/tests/defogger/fixtures/cpu/alloc_attach.c" -o "${TMP}/attach"
{ echo '## Symbols'; nm -n "${TMP}/attach" | awk 'NF>=3{print "0x"$1,$3}'; echo '## End'; } > "${TMP}/attach.map"
python3 - "$DEFOGGER" "$TMP/attach" <<'PY_ATTACH'
import os, select, subprocess as sp, sys, time


def send(p, data):
    p.stdin.write(data.encode())
    p.stdin.flush()


def receive(p, marker):
    deadline = time.monotonic() + 10
    output = b''
    while marker not in output:
        assert select.select([p.stdout], [], [], max(0, deadline - time.monotonic()))[0], output
        chunk = os.read(p.stdout.fileno(), 65536)
        assert chunk, output
        output += chunk
    return output


debug = sp.Popen([sys.argv[1], 'live', '-m', sys.argv[2] + '.map'], stdin=sp.PIPE, stdout=sp.PIPE)
child = sp.Popen([sys.argv[2], str(debug.pid)], stdin=sp.PIPE, stdout=sp.PIPE)
try:
    receive(child, b'R')
    for attempt in (1, 2):
        send(debug, f'attach {child.pid}\nbreak loop_point\n')
        if attempt == 2:
            send(debug, 'allocation start\n')
            receive(debug, b'no endpoints')
        send(debug, 'allocation add alloc attach_alloc\n')
        send(debug, 'allocation start\n')
        receive(debug, b'allocation tracking started')
        send(child, 'a')
        send(debug, 'c\n')
        receive(debug, b'hit breakpoint 1 at')
        send(debug, 'allocation report\ndetach\n')
        report = receive(debug, b'detached')
        assert b' count=1 bytes=16' in report, report
        receive(child, b'K')
        # The restored allocator and user breakpoint must both run detached.
        send(child, 'a')
        receive(child, b'K')
    send(debug, 'quit\n')
    send(child, 'x')
    assert debug.wait(timeout=5) == child.wait(timeout=5) == 0
finally:
    for p in (debug, child):
        if p.poll() is None:
            p.kill()
        p.wait(timeout=5)
PY_ATTACH
echo 'PASS: active allocation tracking across detach and re-attach of the same child'
