#!/usr/bin/env python3
"""Minimal Wayland zwp_virtual_keyboard_v1 test driver for multi-layout XKB tests.

Compiles a real system XKB keymap (us, de, fr, ...) with xkbcomp, uploads it via
zwp_virtual_keyboard_v1.keymap, and sends raw physical evdev scancodes + modifiers.
Never writes to /tmp (uses os.memfd_create).
"""

import os
import socket
import struct
import subprocess
import sys
import time


def wl_str(s: str) -> bytes:
    b = s.encode("utf-8") + b"\x00"
    pad = (4 - (len(b) % 4)) % 4
    return struct.pack("<I", len(b)) + b + (b"\x00" * pad)


def wl_msg(oid: int, op: int, payload: bytes = b"") -> bytes:
    sz = 8 + len(payload)
    return struct.pack("<II", oid, (sz << 16) | op) + payload


def send_with_fd(sock: socket.socket, data: bytes, fd: int):
    cmsg = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, struct.pack("i", fd))]
    sock.sendmsg([data], cmsg)


def compile_xkb_layout(layout: str) -> bytes:
    xkb_in = (
        "xkb_keymap {\n"
        '  xkb_keycodes  { include "evdev+aliases(qwerty)" };\n'
        '  xkb_types     { include "complete" };\n'
        '  xkb_compat    { include "complete" };\n'
        f'  xkb_symbols   {{ include "pc+{layout}+inet(evdev)" }};\n'
        "};\n"
    ).encode("ascii")
    res = subprocess.run(
        ["xkbcomp", "-xkb", "-I/usr/share/X11/xkb", "-", "-"],
        input=xkb_in,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    return res.stdout + b"\x00"


def main():
    if len(sys.argv) < 3:
        print("Usage: send_xkb_keys.py <layout:us|de|fr> <evdev[:mods]> ...", file=sys.stderr)
        sys.exit(2)

    layout = sys.argv[1]
    key_specs = []
    for arg in sys.argv[2:]:
        if ":" in arg:
            k, m = arg.split(":", 1)
            key_specs.append((int(k), int(m)))
        else:
            key_specs.append((int(arg), 0))

    disp = os.environ.get("WAYLAND_DISPLAY", "wayland-0")
    xdg = os.environ.get("XDG_RUNTIME_DIR", "")
    sock_path = disp if disp.startswith("/") else os.path.join(xdg, disp)

    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(sock_path)

    # 1. Registry + sync
    s.sendall(wl_msg(1, 1, struct.pack("<I", 2)) + wl_msg(1, 0, struct.pack("<I", 3)))
    buf = b""
    seat_name = None
    vkm_name = None
    sync_done = False
    while not sync_done:
        chunk = s.recv(65536)
        if not chunk:
            break
        buf += chunk
        while len(buf) >= 8:
            oid, szop = struct.unpack("<II", buf[:8])
            sz, op = szop >> 16, szop & 0xFFFF
            if len(buf) < sz:
                break
            body = buf[8:sz]
            buf = buf[sz:]
            if oid == 2 and op == 0:
                gname, slen = struct.unpack("<II", body[:8])
                iface = body[8 : 8 + slen - 1].decode("utf-8", "replace")
                if iface == "wl_seat":
                    seat_name = gname
                elif iface == "zwp_virtual_keyboard_manager_v1":
                    vkm_name = gname
            elif oid == 3 and op == 0:
                sync_done = True

    if seat_name is None or vkm_name is None:
        print(f"Missing globals: seat={seat_name}, vkm={vkm_name}", file=sys.stderr)
        sys.exit(1)

    # 2. Bind wl_seat (id=4) and zwp_virtual_keyboard_manager_v1 (id=5)
    s.sendall(
        wl_msg(2, 0, struct.pack("<I", seat_name) + wl_str("wl_seat") + struct.pack("<II", 5, 4))
        + wl_msg(
            2,
            0,
            struct.pack("<I", vkm_name)
            + wl_str("zwp_virtual_keyboard_manager_v1")
            + struct.pack("<II", 1, 5),
        )
        # create_virtual_keyboard(seat=4, id=6)
        + wl_msg(5, 0, struct.pack("<II", 4, 6))
    )

    # 3. Compile & send XKB keymap over memfd
    km_bytes = compile_xkb_layout(layout)
    fd = os.memfd_create("xkb-test", os.MFD_CLOEXEC)
    try:
        os.write(fd, km_bytes)
        os.lseek(fd, 0, os.SEEK_SET)
        # zwp_virtual_keyboard_v1.keymap(format=1, size=len)
        send_with_fd(s, wl_msg(6, 0, struct.pack("<II", 1, len(km_bytes))), fd)
    finally:
        os.close(fd)

    # Roundtrip + settle so compositor forwards keymap to client
    s.sendall(wl_msg(1, 0, struct.pack("<I", 7)))
    time.sleep(0.08)

    # 4. Send physical evdev keycodes + modifiers
    t_ms = 100
    for evdev, mods in key_specs:
        if mods:
            s.sendall(wl_msg(6, 2, struct.pack("<IIII", mods, 0, 0, 0)))
            time.sleep(0.015)
        s.sendall(wl_msg(6, 1, struct.pack("<III", t_ms, evdev, 1)))
        t_ms += 10
        time.sleep(0.02)
        s.sendall(wl_msg(6, 1, struct.pack("<III", t_ms, evdev, 0)))
        t_ms += 10
        if mods:
            s.sendall(wl_msg(6, 2, struct.pack("<IIII", 0, 0, 0, 0)))
        time.sleep(0.03)

    # Final sync roundtrip
    s.sendall(wl_msg(1, 0, struct.pack("<I", 8)))
    time.sleep(0.06)
    s.close()


if __name__ == "__main__":
    main()
