"""Compare the live allocation report to a deterministic ledger with pointer reuse."""
import os
from pathlib import Path
import random
import re
import subprocess as sp
import tempfile


ROOT = Path(__file__).resolve().parents[2]
DEBUGGER = os.environ.get('DEFOGGER', ROOT / 'defogger')
SOURCE = r'''
#include <stdio.h>
#include <stdint.h>

// An opaque handle stands in for a block: only pointer identity and requested
// size matter. The monitor must never try to read the payload.
static unsigned char handles[8192];
__attribute__((noinline)) void *allocate(size_t bytes, unsigned index) {
    return handles + index;
}
__attribute__((noinline)) void dispose(void *ptr) {}
__attribute__((noinline)) void finish_window(void) {}
int main(int argc, char **argv) {
    unsigned site, index, bytes;
    FILE *input = fopen(argv[1], "r");
    if (!input) return 1;
    while (fscanf(input, "%u %u %u", &site, &index, &bytes) == 3) {
        switch (site) {
        case 0: dispose(handles + index); break;
        case 1: allocate(bytes, index); break;
        case 2: allocate(bytes, index); break;
        case 3: allocate(bytes, index); break;
        default: return 2;
        }
    }
    finish_window();
    return fclose(input);
}
'''


def exercise(folder, bits):
    program = folder / 'ledger'
    sp.run(['cc', f'-m{bits}', '-O0', '-fno-pie', '-no-pie', '-fno-omit-frame-pointer',
            '-x', 'c', '-', '-o', program], input=SOURCE, text=True, check=True)
    symbols = {name: int(address, 16) for address, name in re.findall(
        r'^([0-9a-f]+) T (\w+)$', sp.check_output(['nm', program], text=True), re.M)}
    rng = random.Random(307)
    live = {}
    events = folder / 'events'
    with events.open('w') as out:
        for i in range(5000):
            site, size = rng.randrange(1, 4), rng.randrange(1, 10000000)
            print(site, i, size, file=out)
            live[i] = site, size
        for _ in range(2000):
            i = rng.randrange(6000)
            if i in live:
                print(0, i, 0, file=out)
                del live[i]
            if rng.randrange(3):
                site, size = rng.randrange(1, 4), rng.randrange(1, 10000000)
                print(site, i, size, file=out)
                live[i] = site, size
    expected = []
    for site in range(1, 4):
        sizes = [n for owner, n in live.values() if owner == site]
        expected.append((len(sizes), sum(sizes)))
    commands = [f'run {program} {events}', f'break {symbols["finish_window"]:#x}',
                f'allocation add alloc {symbols["allocate"]:#x}',
                f'allocation add free {symbols["dispose"]:#x}', 'allocation start', 'c',
                'allocation stop', 'allocation report', 'c', 'quit']
    result = sp.run([DEBUGGER, *(arg for cmd in commands for arg in ('-e', cmd))],
                    capture_output=True, text=True, timeout=90)
    rows = re.findall(r'^caller=0x[0-9a-fA-F]+.*? count=(\d+) bytes=(\d+)', result.stdout, re.M)
    got = sorted((int(n), int(size)) for n, size in rows)
    assert result.returncode == 0 and 'exited with code 0' in result.stdout, result
    assert got == sorted(expected), (expected, got, result.stdout[-1200:])
    print(f'PASS: {bits}-bit pointer reuse, {len(live)} live blocks, exact per-caller totals')


with tempfile.TemporaryDirectory() as tmp:
    exercise(Path(tmp), 64)
    exercise(Path(tmp), 32)
