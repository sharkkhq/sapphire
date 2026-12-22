"""Exercise only our own child, which authorizes this specific debugger PID."""
import ctypes
import os
from pathlib import Path
import re
import select
import subprocess as sp
import sys
import tempfile
import time


def send(proc, command):
    proc.stdin.write(command.encode())
    proc.stdin.flush()


def until(proc, marker):
    deadline = time.monotonic() + 10
    data = b''
    while marker not in data:
        assert select.select([proc.stdout], [], [], max(0, deadline - time.monotonic()))[0], data
        chunk = os.read(proc.stdout.fileno(), 65536)
        assert chunk, data
        data += chunk
    return data


def tracers(child):
    tasks = Path(f'/proc/{child.pid}/task')
    result = {}
    for p in tasks.iterdir():
        try:
            status = (p / 'status').read_text()
        except (FileNotFoundError, ProcessLookupError):
            # A joined thread may leave procfs between readdir and open.
            continue
        result[int(p.name)] = int(re.search(r'TracerPid:\s*(\d+)', status)[1])
    return result


def exercise(program, ending):
    debug = sp.Popen([sys.argv[1], 'live'], stdin=sp.PIPE, stdout=sp.PIPE)
    child = sp.Popen([program, str(debug.pid)], stdin=sp.PIPE, stdout=sp.PIPE)
    try:
        marker, restored, changed, parent_only = until(child, b'\n').decode().split()
        initial = tracers(child)
        assert len(initial) == 35 and set(initial.values()) == {0}
        attach = f'attach {child.pid}\n'
        if ending == 'quit':
            # Force EPERM partway through acquisition and inspect rollback
            # while Defogger remains alive, before kernel exit cleanup.
            tid = max(initial)
            ptrace = ctypes.CDLL(None).ptrace
            assert ptrace(0x4206, tid, 0, 0) == 0  # SEIZE
            try:
                send(debug, attach)
                until(debug, b'error: attach failed')
                assert tracers(child) == {**initial, tid: os.getpid()}
            finally:
                assert ptrace(0x4207, tid, 0, 0) == 0  # INTERRUPT
                assert os.WIFSTOPPED(os.waitpid(tid, 0x40000000)[1])
                assert ptrace(17, tid, 0, 0) == 0  # DETACH

        send(debug, attach + f'info threads\nbreak {restored}\nhbreak {marker}\nbreak {changed}\n')
        out = until(debug, b'breakpoint 3 at')
        assert set(map(int, re.findall(rb'tid=(\d+)', out))) == set(initial), out
        assert set(tracers(child).values()) == {debug.pid}
        if ending == 'retry':
            # MADV_DONTFORK forces a real failed peek in the fork copy.
            send(debug, f'break {parent_only}\n')
            until(debug, b'breakpoint 4 at')
        if ending in ('signal', 'nopass'):
            send(child, 's' if ending == 'signal' else 'n')
            send(debug, 'c\n')
            until(debug, b'stopped by signal 10')
            send(debug, 'thread 1\n')
            until(debug, b'switched to thread 1')
            if ending == 'nopass':
                send(debug, 'handle 10 nopass\n')
                until(debug, b': nopass')
        else:
            send(child, 'v' if ending == 'shared' else 'g')
            send(debug, 'c\n')
            until(debug, b'hit hbreak 2')
            send(debug, 'c\n')
            if ending in ('shared', 'retry'):
                reason = until(debug, b'stopped for detach')
                assert (b'may share memory' if ending == 'shared' else b'release failed') in reason, reason
            else:
                until(debug, b'hit hbreak 2')
                current = tracers(child)
                assert len(current) == 36 and set(current.values()) == {debug.pid}, current
        if ending == 'EOF':
            send(debug, 'c\n')
            until(debug, b'hit breakpoint 1')
        send(debug, attach)
        until(debug, b'detach the current target first')
        send(debug, 'run\n')
        until(debug, b'detach the current target first')
        if ending == 'detach':
            send(debug, 'detach\n')
            until(debug, b'detached')
        if ending == 'retry':
            for cmd in ('detach', 'quit'):
                send(debug, cmd + '\n')
                until(debug, b'incomplete breakpoint restoration or detach')
                assert set(tracers(child).values()) == {debug.pid}
        if ending == 'quit':
            send(debug, 'quit\n')
            assert debug.wait(timeout=5) == 0
        if ending == 'pipe':
            debug.stdout.close()
            send(debug, 'info threads\n')
            assert debug.wait(timeout=5) == 141
        debug.stdin.close()
        assert debug.wait(timeout=5) == {'pipe': 141, 'retry': 1}.get(ending, 0)
        until(child, b'completed')
        final = tracers(child)
        assert initial.keys() <= final.keys() and set(final.values()) == {0}, final
        send(child, 'q')
        assert child.wait(timeout=5) == 0
        print(f'PASS: attach threads, clone, breakpoint cleanup on {ending}')
    finally:
        for proc in (debug, child):
            if proc.poll() is None:
                proc.kill()
            proc.wait(timeout=5)


with tempfile.TemporaryDirectory() as tmp:
    program = Path(tmp) / 'attach_threads'
    source = Path(__file__).parent / 'fixtures/cpu/attach_threads.c'
    sp.run(['cc', '-pthread', '-O0', source, '-o', program], check=True)
    for ending in ('quit', 'EOF', 'detach', 'pipe', 'signal', 'nopass', 'shared', 'retry'):
        exercise(program, ending)

    # Adopt just the fixture launched by our debugger, so EXITKILL is
    # observable through waitpid even when the host init reaps promptly.
    assert ctypes.CDLL(None).prctl(36, 1, 0, 0, 0) == 0  # PR_SET_CHILD_SUBREAPER
    out = sp.check_output([sys.argv[1], '-e', 'c', '-e', 'info threads', '-e', 'quit',
                           '--', program, '0'], timeout=10)
    assert len(set(re.findall(rb'tid=(\d+)', out))) == 35, out
    pid = int(re.search(rb'launched pid (\d+)', out)[1])
    status = os.waitpid(pid, 0)[1]
    assert os.WIFSIGNALED(status) and os.WTERMSIG(status) == 9, status
    print('PASS: debugger-launched fixture retains EXITKILL')
