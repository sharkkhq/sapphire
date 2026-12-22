#!/usr/bin/env python3
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SAPPHIRE = Path(os.environ.get("SAPPHIRE", ROOT / "sapphire"))
DEFOGGER = os.environ.get("DEFOGGER")
SIGNALS = {
    "INT": signal.SIGINT,
    "TERM": signal.SIGTERM,
    "HUP": signal.SIGHUP,
}

FIXTURE = r'''
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <unistd.h>

static atomic_long main_hits;
static atomic_long worker_hits;

__attribute__((noinline)) void probe_main(void) {
    atomic_fetch_add_explicit(&main_hits, 1, memory_order_relaxed);
}
__attribute__((noinline)) void probe_worker(void) {
    atomic_fetch_add_explicit(&worker_hits, 1, memory_order_relaxed);
}

static void *worker(void *unused) {
    (void)unused;
    for (int i = 0; i < 400; ++i) {
        probe_worker();
        usleep(2000);
    }
    return 0;
}

int main(int argc, char **argv) {
    pthread_t thread;
    if (argc == 2) {
        long tracer = strtol(argv[1], 0, 10);
        if (tracer <= 0 || prctl(PR_SET_PTRACER, (unsigned long)tracer, 0, 0, 0) != 0)
            return 90;
    }
    printf("READY %d\n", getpid());
    fflush(stdout);
    if (pthread_create(&thread, 0, worker, 0) != 0)
        return 91;
    for (int i = 0; i < 400; ++i) {
        probe_main();
        usleep(2000);
    }
    if (pthread_join(thread, 0) != 0)
        return 92;
    printf("DONE %ld %ld\n", atomic_load(&main_hits), atomic_load(&worker_hits));
    return 0;
}
'''


def wait_for(predicate, timeout, message):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        value = predicate()
        if value:
            return value
        time.sleep(0.02)
    raise AssertionError(message)


def read_text(path):
    try:
        return path.read_text(errors="replace")
    except FileNotFoundError:
        return ""


def wait_dead(pid, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            stat = Path(f"/proc/{pid}/stat").read_text().split()[2]
            if stat == "Z":
                return True
        except FileNotFoundError:
            return True
        time.sleep(0.02)
    return False


def symbol(binary, name):
    out = subprocess.check_output(["nm", "-n", binary], text=True)
    match = re.search(rf"^([0-9a-fA-F]+)\s+T\s+{re.escape(name)}$", out, re.M)
    assert match, f"missing fixture symbol {name}"
    return int(match.group(1), 16)


def send(fd, text):
    os.write(fd, text.encode())


def close_writer(fd):
    try:
        os.close(fd)
    except OSError:
        pass


def run_mode(work, debugger, fixture, main_addr, worker_addr, sig_name, mode):
    proc = writer = output = target = None
    target_proc = None
    label = f"{mode}-{sig_name}"
    try:
        if mode == "launch":
            fifo = work / f"launch-{sig_name}.fifo"
            os.mkfifo(fifo)
            output = work / f"launch-{sig_name}.out"
            writer = os.open(fifo, os.O_RDWR | os.O_NONBLOCK)
            os.set_blocking(writer, True)
            out = open(output, "wb")
            proc = subprocess.Popen([debugger, "live"], stdin=writer, stdout=out, stderr=subprocess.STDOUT)
            send(writer, f"run {fixture}\ntracepoint 0x{main_addr:x}\ntracepoint 0x{worker_addr:x}\n" + "continue\n" * 8)
        else:
            fifo = work / f"attach-{sig_name}.fifo"
            os.mkfifo(fifo)
            output = work / f"attach-{sig_name}.out"
            writer = os.open(fifo, os.O_RDWR | os.O_NONBLOCK)
            os.set_blocking(writer, True)
            out = open(output, "wb")
            proc = subprocess.Popen([debugger, "live"], stdin=writer, stdout=out, stderr=subprocess.STDOUT)
            target_out = work / f"attach-{sig_name}.target"
            target_file = open(target_out, "wb")
            target_proc = subprocess.Popen(
                [fixture, str(proc.pid)], stdout=target_file, stderr=subprocess.STDOUT
            )
            target = target_proc.pid
            wait_for(
                lambda: "READY" in read_text(target_out), 5, f"{label}: target did not start"
            )
            send(writer, f"attach {target}\ntracepoint 0x{main_addr:x}\ntracepoint 0x{worker_addr:x}\n" + "continue\n" * 8)

        def two_threads_probed():
            text = read_text(output)
            one = [int(x) for x in re.findall(r"tp_id=1 hit=(\d+)", text)]
            two = [int(x) for x in re.findall(r"tp_id=2 hit=(\d+)", text)]
            return one and two and max(one) >= 2 and max(two) >= 2

        try:
            wait_for(two_threads_probed, 10, f"{label}: both application threads did not re-enter probed sites")
        except AssertionError as error:
            raise AssertionError(f"{error}\n{read_text(output)}") from error
        if mode == "launch":
            match = re.search(r"launched pid (\d+)", read_text(output))
            assert match, f"{label}: no launched PID"
            target = int(match.group(1))
        proc.send_signal(SIGNALS[sig_name])
        status = proc.wait(timeout=10)
        expected = 128 + SIGNALS[sig_name]
        assert status == expected, f"{label}: debugger exit {status}, expected {expected}"

        if mode == "launch":
            assert wait_dead(target), f"{label}: launched child {target} survived"
        else:
            target_status = target_proc.wait(timeout=10)
            assert target_status == 0, f"{label}: attached target exit {target_status}"
            target_text = read_text(target_out)
            done = re.search(r"DONE (\d+) (\d+)", target_text)
            assert done, f"{label}: detached target did not complete: {target_text!r}"
            trace = read_text(output)
            one = max(map(int, re.findall(r"tp_id=1 hit=(\d+)", trace)))
            two = max(map(int, re.findall(r"tp_id=2 hit=(\d+)", trace)))
            assert int(done.group(1)) > one, f"{label}: main site did not re-execute after detach"
            assert int(done.group(2)) > two, f"{label}: worker site did not re-execute after detach"
    finally:
        if writer is not None:
            close_writer(writer)
        if proc is not None and proc.poll() is None:
            proc.kill()
            proc.wait()
        if target_proc is not None and target_proc.poll() is None:
            target_proc.kill()
            target_proc.wait()


def test_prompt(work, debugger, fixture, main_addr, worker_addr, signum):
    """An open, idle stdin must not prevent detaching at a stopped allocation site."""
    output = work / f"prompt-{signum}.out"
    with output.open('wb') as out, subprocess.Popen(
            [debugger, 'live'], stdin=subprocess.PIPE, stdout=out, stderr=subprocess.STDOUT) as proc:
        with subprocess.Popen([fixture, str(proc.pid)], stdout=subprocess.PIPE) as child:
            try:
                assert child.stdout.readline().startswith(b'READY ')
                send(proc.stdin.fileno(), f'attach {child.pid}\nallocation add alloc 0x{main_addr:x}\n'
                     f'allocation add free 0x{worker_addr:x}\nallocation start\n')
                wait_for(lambda: 'allocation tracking started' in read_text(output), 5, 'probes not armed')
                proc.send_signal(signum)
                assert proc.wait(timeout=5) == 128 + signum, read_text(output)
                assert child.wait(timeout=5) == 0
                assert child.stdout.readline().strip() == b'DONE 400 400'
            finally:
                if proc.poll() is None: proc.kill()
                if child.poll() is None: child.kill()


def main():
    if sys.platform != "linux" or os.uname().machine != "x86_64":
        print("SKIP: Linux x86-64 ptrace signal test")
        return
    cc = shutil.which("cc")
    nm = shutil.which("nm")
    if not cc or not nm:
        raise SystemExit("FAIL: cc and nm are required")
    with tempfile.TemporaryDirectory(prefix="defogger-alloc-signal-") as td:
        work = Path(td)
        source = work / "fixture.c"
        fixture = work / "fixture"
        source.write_text(FIXTURE)
        subprocess.check_call([cc, "-O0", "-g", "-pthread", "-no-pie", str(source), "-o", str(fixture)])
        main_addr = symbol(fixture, "probe_main")
        worker_addr = symbol(fixture, "probe_worker")
        if DEFOGGER:
            debugger = str(Path(DEFOGGER).resolve())
        else:
            debugger = str(work / "defogger")
            subprocess.check_call([
                str(SAPPHIRE), "build", "--target", "sysv_x64", "--opt", "safe",
                str(ROOT / "tools/defogger/main.asm"), "-o", debugger,
            ])
            os.chmod(debugger, 0o755)
        for sig_name in SIGNALS:
            test_prompt(work, debugger, fixture, main_addr, worker_addr, SIGNALS[sig_name])
            run_mode(work, debugger, fixture, main_addr, worker_addr, sig_name, "launch")
            run_mode(work, debugger, fixture, main_addr, worker_addr, sig_name, "attach")
    print("PASS: CPU signal cleanup restores idle allocation probes and running tracepoints; launched children are reaped; attached targets continue")


if __name__ == "__main__":
    main()
