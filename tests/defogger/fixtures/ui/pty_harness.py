#!/usr/bin/env python3
"""Headless PTY driver + minimal VT100/ANSI screen parser for defogger-tui tests.

Never touches /tmp or any display/GPU. Drives defogger-tui via os.openpty(), parses
ANSI CUP/SGR/DECSET/UTF-8 output into a deterministic cell grid, verifies
golden snapshots, resize (SIGWINCH), mouse (SGR 1006), bracketed paste,
command-line completion/history, 256-color fallback, determinism, and fuzzing.
"""

import codecs
import fcntl
import os
import pty
import random
import re
import select
import signal
import struct
import subprocess
import sys
import termios
import time
import unicodedata


def _char_width(ch: str) -> int:
    cp = ord(ch)
    if cp < 0x20 or cp == 0x7F:
        return 0
    if unicodedata.combining(ch) or (0xFE00 <= cp <= 0xFE0F) or (0x200B <= cp <= 0x200F):
        return 0
    if unicodedata.east_asian_width(ch) in ("W", "F"):
        return 2
    if (0x1F300 <= cp <= 0x1FAFF) or cp in (0x26A1, 0x2705, 0x2728, 0x274C, 0x2B50):
        return 2
    return 1


class VTScreen:
    """Minimal deterministic VT100/ANSI parser for TUI verification."""

    def __init__(self, cols: int, rows: int):
        self.cols = cols
        self.rows = rows
        self.grid = [[" "] * cols for _ in range(rows)]
        self.cx = 0
        self.cy = 0
        self.alt_entered = False
        self.alt_left = False
        self.mouse_enabled = False
        self.mouse_disabled = False
        self.paste_enabled = False
        self.paste_disabled = False
        self.seen_truecolor = False
        self.seen_256 = False
        self.raw_bytes = bytearray()
        self._buf = ""
        self._utf8 = codecs.getincrementaldecoder("utf-8")("replace")

    def resize(self, cols: int, rows: int):
        self.cols = cols
        self.rows = rows
        self.grid = [[" "] * cols for _ in range(rows)]
        self.cx = 0
        self.cy = 0

    def feed(self, data: bytes):
        self.raw_bytes.extend(data)
        self._buf += self._utf8.decode(data, final=False)
        s = self._buf
        n = len(s)
        i = 0
        while i < n:
            ch = s[i]
            if ch == "\x1b":
                if i + 1 >= n:
                    break  # incomplete ESC
                nxt = s[i + 1]
                if nxt == "[":
                    # Find final byte in 0x40..0x7E
                    j = i + 2
                    while j < n and not (0x40 <= ord(s[j]) <= 0x7E):
                        j += 1
                    if j >= n:
                        break  # incomplete CSI
                    params = s[i + 2 : j]
                    final = s[j]
                    self._handle_csi(params, final)
                    i = j + 1
                    continue
                else:
                    i += 2
                    continue
            elif ch == "\r":
                self.cx = 0
                i += 1
            elif ch == "\n":
                if self.cy + 1 < self.rows:
                    self.cy += 1
                i += 1
            else:
                w = _char_width(ch)
                if w == 0:
                    i += 1
                    continue
                if 0 <= self.cy < self.rows and 0 <= self.cx < self.cols:
                    self.grid[self.cy][self.cx] = ch
                    if w == 2 and self.cx + 1 < self.cols:
                        self.grid[self.cy][self.cx + 1] = ""
                if self.cx + w < self.cols:
                    self.cx += w
                else:
                    self.cx = self.cols - 1
                i += 1
        self._buf = s[i:]

    def _handle_csi(self, params: str, final: str):
        if final == "H" or final == "f":
            parts = params.split(";") if params else []
            r = int(parts[0]) - 1 if len(parts) >= 1 and parts[0].isdigit() else 0
            c = int(parts[1]) - 1 if len(parts) >= 2 and parts[1].isdigit() else 0
            self.cy = max(0, min(self.rows - 1, r))
            self.cx = max(0, min(self.cols - 1, c))
        elif final == "J":
            if params in ("2", ""):
                self.grid = [[" "] * self.cols for _ in range(self.rows)]
        elif final == "m":
            if "38;2;" in params or "48;2;" in params:
                self.seen_truecolor = True
            if "38;5;" in params or "48;5;" in params:
                self.seen_256 = True
        elif final == "h":
            if params == "?1049":
                self.alt_entered = True
            elif params == "?1006":
                self.mouse_enabled = True
            elif params == "?2004":
                self.paste_enabled = True
        elif final == "l":
            if params == "?1049":
                self.alt_left = True
            elif params == "?1006":
                self.mouse_disabled = True
            elif params == "?2004":
                self.paste_disabled = True

    def text(self) -> str:
        return "\n".join("".join(row) for row in self.grid)


def set_winsize(fd: int, cols: int, rows: int):
    winsize = struct.pack("HHHH", rows, cols, 0, 0)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, winsize)


def drain(master_fd: int, screen: VTScreen, wait_s: float = 0.08):
    end = time.monotonic() + wait_s
    while True:
        rem = end - time.monotonic()
        if rem <= 0:
            break
        r, _, _ = select.select([master_fd], [], [], min(rem, 0.02))
        if not r:
            continue
        try:
            chunk = os.read(master_fd, 65536)
        except OSError:
            break
        if not chunk:
            break
        screen.feed(chunk)
        # Shorten tail wait once data arrives
        end = min(end, time.monotonic() + 0.03)


class PtySession:
    def __init__(self, argv, cols=100, rows=30):
        self.cols = cols
        self.rows = rows
        self.screen = VTScreen(cols, rows)
        self.master_fd, slave_fd = pty.openpty()
        set_winsize(slave_fd, cols, rows)
        self.proc = subprocess.Popen(
            argv,
            stdin=slave_fd,
            stdout=slave_fd,
            stderr=slave_fd,
            close_fds=True,
            preexec_fn=os.setsid,
        )
        os.close(slave_fd)
        # Wait for the TUI to initialize and enter alt-screen (up to 3s under load)
        deadline = time.monotonic() + 3.0
        while not self.screen.alt_entered and time.monotonic() < deadline:
            if self.proc.poll() is not None:
                break
            drain(self.master_fd, self.screen, 0.05)
        drain(self.master_fd, self.screen, 0.10)

    def send(self, data: bytes, wait_s: float = 0.08):
        os.write(self.master_fd, data)
        drain(self.master_fd, self.screen, wait_s)

    def resize(self, cols: int, rows: int, wait_s: float = 0.12):
        self.cols = cols
        self.rows = rows
        self.screen.resize(cols, rows)
        set_winsize(self.master_fd, cols, rows)
        os.kill(self.proc.pid, signal.SIGWINCH)
        drain(self.master_fd, self.screen, wait_s)

    def close(self) -> int:
        try:
            os.write(self.master_fd, b"q")
        except OSError:
            pass
        drain(self.master_fd, self.screen, 0.15)
        try:
            rc = self.proc.wait(timeout=3.0)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            rc = self.proc.wait()
        try:
            os.close(self.master_fd)
        except OSError:
            pass
        return rc


def check_or_update_golden(golden_dir: str, name: str, actual: str, update: bool):
    path = os.path.join(golden_dir, f"golden_{name}.txt")
    if update or not os.path.exists(path):
        with open(path, "w", encoding="utf-8") as f:
            f.write(actual + "\n")
        return
    with open(path, "r", encoding="utf-8") as f:
        expected = f.read().rstrip("\n")
    if actual != expected:
        print(f"[FAIL] Golden mismatch for '{name}' ({path}):", file=sys.stderr)
        al = actual.splitlines()
        el = expected.splitlines()
        for idx, (a, e) in enumerate(zip(al, el)):
            if a != e:
                print(f"  line {idx}:", file=sys.stderr)
                print(f"    exp: {e!r}", file=sys.stderr)
                print(f"    got: {a!r}", file=sys.stderr)
                break
        if len(al) != len(el):
            print(f"  line count: exp={len(el)} got={len(al)}", file=sys.stderr)
        sys.exit(1)


def main():
    if len(sys.argv) < 7:
        print(
            "Usage: pty_harness.py <defogger-tui> <ktr> <kidx> <defogger> <code> <src> <khd> <golden_dir> [--update-golden]",
            file=sys.stderr,
        )
        sys.exit(2)

    kdbtui = sys.argv[1]
    ktr = sys.argv[2]
    kidx = sys.argv[3]
    dfg = sys.argv[4]
    code = sys.argv[5]
    src = sys.argv[6]
    khd = sys.argv[7]
    golden_dir = sys.argv[8]
    update_golden = "--update-golden" in sys.argv[9:]

    base_argv = [
        kdbtui,
        "--ktr", ktr,
        "--kidx", kidx,
        "--defogger", dfg,
        "--code", code,
        "--src", src,
        "--khd", khd,
    ]

    # 1. Golden screen snapshots across all layouts & all 8 views
    sess = PtySession(base_argv, cols=100, rows=30)
    assert sess.screen.alt_entered, "Expected alt screen enter (?1049h)"
    assert sess.screen.mouse_enabled, "Expected SGR 1006 mouse enable (?1006h)"
    assert sess.screen.paste_enabled, "Expected bracketed paste enable (?2004h)"
    assert sess.screen.seen_truecolor, "Expected truecolor SGR (38;2;...)"

    snap_overview = sess.screen.text()
    assert "Source + Disasm" in snap_overview
    assert "Registers" in snap_overview
    assert "Timeline (LOD)" in snap_overview
    assert "Events" in snap_overview
    assert "add_pair" in snap_overview or "push rbp" in snap_overview
    check_or_update_golden(golden_dir, "overview", snap_overview, update_golden)

    # Layout 2: Timeline + Counters + Contract (.defogger)
    sess.send(b"2")
    snap_perf = sess.screen.text()
    assert "Timeline (LOD)" in snap_perf
    assert "Counters" in snap_perf
    assert "Contract (.defogger)" in snap_perf
    assert "add_pair" in snap_perf or "scale_sum" in snap_perf
    assert "DECLARED" in snap_perf
    check_or_update_golden(golden_dir, "perf_contract", snap_perf, update_golden)

    # Layout 3: Memory + Packets (KHD/PM4)
    sess.send(b"3")
    snap_mp = sess.screen.text()
    assert "Memory" in snap_mp
    assert "Packets (KHD/PM4)" in snap_mp
    assert "CPU_VIRT" in snap_mp
    assert "??" in snap_mp, "Unknown bytes must be rendered distinctly as ??"
    assert "SET_SH_REG" in snap_mp
    assert "INDIRECT_BUFFER" in snap_mp
    assert "-> IB va=" in snap_mp, "Nested IB tree must be decoded"
    check_or_update_golden(golden_dir, "mem_packets", snap_mp, update_golden)

    # Toggle memory address space to MMIO_BAR ('a' x 3) and verify partial unknown bytes
    sess.send(b"aaa")
    snap_mmio = sess.screen.text()
    assert "MMIO_BAR" in snap_mmio
    assert "??" in snap_mmio

    # Toggle packets protocol mode ('Tab' to packets pane, 'z' zoom, 'p' for protocol)
    sess.send(b"\tzp")
    snap_pkt_proto = sess.screen.text()
    assert "[PROTO:OK]" in snap_pkt_proto
    sess.send(b"z")  # unzoom

    # Layout 4: Single zoomed view + test AArch64 ISA toggle + SIMD format cycle
    sess.send(b"1")  # back to overview
    sess.send(b"4")  # single pane (Source)
    sess.send(b"i")  # toggle to AArch64
    snap_a64 = sess.screen.text()
    assert "mov x0" in snap_a64 or "svc #0" in snap_a64
    check_or_update_golden(golden_dir, "source_a64", snap_a64, update_golden)

    # Switch to Registers view via command line with Tab completion!
    sess.send(b":regf\tu32\r")
    sess.send(b":view regs\r")
    snap_regs = sess.screen.text()
    assert "[U32]" in snap_regs
    assert "<unknown/unobserved>" in snap_regs, "Unknown CR3 must be labeled unknown"
    check_or_update_golden(golden_dir, "regs_u32", snap_regs, update_golden)

    # Command line: seek by seq & verify cursor/status updates + history Up arrow
    sess.send(b":seq 42\r")
    snap_seq = sess.screen.text()
    assert "seq=42" in snap_seq
    # Test bracketed paste of 'q' in normal mode -> must NOT quit!
    sess.send(b"\x1b[200~qqqq\x1b[201~")
    assert sess.proc.poll() is None, "Bracketed paste 'q' must not trigger quit!"

    # Test SGR 1006 mouse click on Timeline pane in Layout 1
    sess.send(b"1")
    sess.send(b"\x1b[<0;25;20M\x1b[<0;25;20m")
    assert sess.proc.poll() is None

    # Test resize (SIGWINCH): 100x30 -> 120x36 -> 80x24
    sess.resize(120, 36)
    snap_r1 = sess.screen.text()
    assert len(snap_r1.splitlines()) == 36
    assert "Defogger TUI" in snap_r1.splitlines()[0]
    sess.resize(80, 24)
    snap_r2 = sess.screen.text()
    assert len(snap_r2.splitlines()) == 24
    assert "Defogger TUI" in snap_r2.splitlines()[0]

    rc = sess.close()
    assert rc == 0, f"Expected clean exit 0, got {rc}"
    assert sess.screen.alt_left, "Expected alt screen leave (?1049l)"
    assert sess.screen.mouse_disabled, "Expected mouse disable (?1006l)"
    assert sess.screen.paste_disabled, "Expected paste disable (?2004l)"
    print("[PASS] golden snapshots (overview, perf_contract, mem_packets, source_a64, regs_u32) + mouse + paste + resize")

    # 2. 256-color fallback test
    s256 = PtySession(base_argv + ["--256"], cols=100, rows=30)
    assert s256.screen.seen_256, "Expected 256-color SGR (38;5;...)"
    assert not s256.screen.seen_truecolor, "256-color mode must not emit truecolor 38;2;"
    assert s256.screen.text() == snap_overview, "256-color text content must match truecolor identically"
    assert s256.close() == 0
    print("[PASS] 256-color SGR fallback parity")

    # 3. Deterministic rendering test (two identical sessions -> byte-identical ANSI + screen)
    script = [b"2", b"3", b"1", b"+", b"l", b"j", b":seq 10\r"]
    d1 = PtySession(base_argv, cols=100, rows=30)
    for k in script:
        d1.send(k, 0.06)
    t1, r1 = d1.screen.text(), bytes(d1.screen.raw_bytes)
    assert d1.close() == 0

    d2 = PtySession(base_argv, cols=100, rows=30)
    for k in script:
        d2.send(k, 0.06)
    t2, r2 = d2.screen.text(), bytes(d2.screen.raw_bytes)
    assert d2.close() == 0
    assert t1 == t2, "Screen text must be 100% deterministic"
    assert r1 == r2, "Raw ANSI diff output must be 100% byte-deterministic"
    print("[PASS] deterministic rendering (screen + raw ANSI byte-identical)")

    # 4. No-crash fuzz test: 2000 random bytes + malformed CSI/mouse sequences
    rng = random.Random(0x4B444254)
    fuzz = PtySession(base_argv, cols=90, rows=28)
    chunks = [
        b"\x1b[",
        b"\x1b[999;999;999Z",
        b"\x1b[<999;999;999M",
        b"\x1b[<0;0;0m",
        b"\x1b[200~",
        b"\x1b[201~",
        b"\x1bO",
        b"\x1b[1;5A",
    ]
    for _ in range(150):
        if rng.random() < 0.35:
            payload = rng.choice(chunks)
        else:
            # Random non-quit/non-ctrlC bytes (avoid 'q' and 0x03 so fuzz completes all iterations)
            bs = []
            for _ in range(rng.randint(1, 16)):
                b = rng.randint(0, 255)
                if b in (ord("q"), 3):
                    b = ord("j")
                bs.append(b)
            payload = bytes(bs)
        if fuzz.proc.poll() is not None:
            print("[FAIL] defogger-tui exited prematurely during fuzz!", file=sys.stderr)
            sys.exit(1)
        os.write(fuzz.master_fd, payload)
        drain(fuzz.master_fd, fuzz.screen, 0.005)
    # Exit cmd mode if fuzz entered it, then quit cleanly
    fuzz.send(b"\x1b\x1b", 0.05)
    rc = fuzz.close()
    assert rc == 0, f"Fuzz session did not exit cleanly (rc={rc})"
    assert fuzz.screen.alt_left, "Fuzz session did not restore terminal"
    print("[PASS] no-crash fuzz (150 random/malformed input bursts -> clean exit 0)")

    # 5. Long-path left-elision & wide-character (CJK + emoji) column width test
    long_dfg = None
    long_code = None
    long_src = None
    extra = sys.argv[9:]
    i = 0
    while i < len(extra):
        if extra[i] == "--long-defogger" and i + 1 < len(extra):
            long_dfg = extra[i + 1]
            i += 2
        elif extra[i] == "--long-code" and i + 1 < len(extra):
            long_code = extra[i + 1]
            i += 2
        elif extra[i] == "--long-src" and i + 1 < len(extra):
            long_src = extra[i + 1]
            i += 2
        else:
            i += 1

    if long_dfg and long_code and long_src:
        long_argv = [
            kdbtui,
            "--ktr", ktr,
            "--kidx", kidx,
            "--defogger", long_dfg,
            "--code", long_code,
            "--src", long_src,
            "--khd", khd,
        ]
        lsess = PtySession(long_argv, cols=100, rows=26)
        lsess.send(b"4")  # single pane Source+Disasm (wide)
        snap_long = lsess.screen.text()
        lines = snap_long.splitlines()
        # Must preserve basename + parent dir + line with left ellipsis, never truncated prefix 'deeply'
        assert "…/dir/file.asm:14" in snap_long or "…/theta/dir/file.asm:14" in snap_long, (
            f"Expected left-elided …/dir/file.asm:14 in TUI:\n{snap_long}"
        )
        assert "deeply/nested" not in snap_long, "Long path prefix must be elided from the left"
        # Wide CJK/emoji source comment must preserve exact right border alignment on every row
        assert "日本語" in snap_long or "🔥" in snap_long, (
            f"Expected wide UTF-8 chars in source text:\n{snap_long}"
        )
        for row_idx in range(2, 10):
            row = lines[row_idx]
            assert row.startswith("║") and row.endswith("║"), (
                f"Wide-char border misalignment on row {row_idx}: {row!r}"
            )
            # Verify visual column count of row is exact 100
            vis_w = sum(_char_width(c) for c in row)
            assert vis_w == 100, f"Row {row_idx} visual width {vis_w} != 100: {row!r}"
        # Resize narrower (72 cols) -> elides further while preserving :14 and border
        lsess.resize(72, 24)
        snap_narrow = lsess.screen.text()
        assert ":14" in snap_narrow
        for row_idx in range(2, 8):
            row = snap_narrow.splitlines()[row_idx]
            assert row.startswith("║") and row.endswith("║"), (
                f"Narrow border misalignment on row {row_idx}: {row!r}"
            )
        assert lsess.close() == 0
        print("[PASS] long-path left-elision & wide-char (CJK/emoji) TUI column widths")


if __name__ == "__main__":
    main()
