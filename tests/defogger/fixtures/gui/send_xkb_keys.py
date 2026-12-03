#!/usr/bin/env python3
"""Minimal Wayland zwp_virtual_keyboard_v1 test driver for multi-layout XKB tests.

Uses self-contained, pinned, deterministic XKB keymap strings (US, DE QWERTZ, FR AZERTY)
with full xkb_keycodes, xkb_types (ONE_LEVEL/TWO_LEVEL/ALPHABETIC/FOUR_LEVEL), xkb_symbols,
and modifier_map — zero dependency on host xkbcomp or /usr/share/X11/xkb versions.
Never writes to /tmp (uses os.memfd_create).
"""

import os
import socket
import struct
import sys
import time


_XKB_COMMON_HEADER = """\
xkb_keymap {
xkb_keycodes "pinned_evdev" {
    minimum = 8;
    maximum = 255;
    <ESC>  = 9;
    <AE01> = 10;
    <AE02> = 11;
    <AE03> = 12;
    <AE04> = 13;
    <BKSP> = 22;
    <TAB>  = 23;
    <AD01> = 24;
    <AD02> = 25;
    <AD06> = 29;
    <AD12> = 35;
    <RTRN> = 36;
    <LCTL> = 37;
    <AC01> = 38;
    <AC10> = 47;
    <LFSH> = 50;
    <AB01> = 52;
    <AB09> = 60;
    <AB10> = 61;
    <RTSH> = 62;
    <LALT> = 64;
    <SPCE> = 65;
    <CAPS> = 66;
};
xkb_types "pinned_complete" {
    type "ONE_LEVEL" {
        modifiers = none;
    };
    type "TWO_LEVEL" {
        modifiers = Shift;
        map[Shift] = Level2;
    };
    type "ALPHABETIC" {
        modifiers = Shift+Lock;
        map[Shift] = Level2;
        map[Lock] = Level2;
    };
    type "FOUR_LEVEL" {
        modifiers = Shift+Mod5;
        map[Shift] = Level2;
        map[Mod5] = Level3;
        map[Shift+Mod5] = Level4;
    };
};
xkb_compat "pinned" { };
"""

_XKB_COMMON_MODS = """\
    key <ESC>  { [ Escape ] };
    key <BKSP> { [ BackSpace ] };
    key <TAB>  { [ Tab, ISO_Left_Tab ] };
    key <RTRN> { [ Return ] };
    key <SPCE> { [ space ] };
    modifier_map Shift   { <LFSH>, <RTSH> };
    modifier_map Lock    { <CAPS> };
    modifier_map Control { <LCTL> };
    modifier_map Mod1    { <LALT> };
};
};
"""

PINNED_KEYMAPS = {
    "us": (
        _XKB_COMMON_HEADER
        + 'xkb_symbols "pinned_us" {\n'
        + '    key <AE01> { type="TWO_LEVEL", symbols[Group1]=[ 1, exclam ] };\n'
        + '    key <AE02> { type="TWO_LEVEL", symbols[Group1]=[ 2, at ] };\n'
        + '    key <AE03> { type="TWO_LEVEL", symbols[Group1]=[ 3, numbersign ] };\n'
        + '    key <AE04> { type="TWO_LEVEL", symbols[Group1]=[ 4, dollar ] };\n'
        + '    key <AD01> { type="ALPHABETIC", symbols[Group1]=[ q, Q ] };\n'
        + '    key <AD02> { type="ALPHABETIC", symbols[Group1]=[ w, W ] };\n'
        + '    key <AD06> { type="ALPHABETIC", symbols[Group1]=[ y, Y ] };\n'
        + '    key <AC01> { type="ALPHABETIC", symbols[Group1]=[ a, A ] };\n'
        + '    key <AC10> { type="TWO_LEVEL", symbols[Group1]=[ semicolon, colon ] };\n'
        + '    key <AB01> { type="ALPHABETIC", symbols[Group1]=[ z, Z ] };\n'
        + '    key <AB09> { type="TWO_LEVEL", symbols[Group1]=[ period, greater ] };\n'
        + '    key <AB10> { type="TWO_LEVEL", symbols[Group1]=[ slash, question ] };\n'
        + _XKB_COMMON_MODS
    ),
    "de": (
        _XKB_COMMON_HEADER
        + 'xkb_symbols "pinned_de" {\n'
        + '    key <AE01> { type="FOUR_LEVEL", symbols[Group1]=[ 1, exclam, onesuperior, exclamdown ] };\n'
        + '    key <AE02> { type="FOUR_LEVEL", symbols[Group1]=[ 2, quotedbl, twosuperior, oneeighth ] };\n'
        + '    key <AD01> { type="ALPHABETIC", symbols[Group1]=[ q, Q ] };\n'
        + '    key <AD02> { type="ALPHABETIC", symbols[Group1]=[ w, W ] };\n'
        + '    key <AD06> { type="ALPHABETIC", symbols[Group1]=[ z, Z ] };\n'
        + '    key <AD12> { type="TWO_LEVEL", symbols[Group1]=[ plus, asterisk ] };\n'
        + '    key <AC01> { type="ALPHABETIC", symbols[Group1]=[ a, A ] };\n'
        + '    key <AC10> { type="ALPHABETIC", symbols[Group1]=[ odiaeresis, Odiaeresis ] };\n'
        + '    key <AB01> { type="ALPHABETIC", symbols[Group1]=[ y, Y ] };\n'
        + '    key <AB09> { type="FOUR_LEVEL", symbols[Group1]=[ period, colon, U2026, division ] };\n'
        + '    key <AB10> { type="TWO_LEVEL", symbols[Group1]=[ minus, underscore ] };\n'
        + _XKB_COMMON_MODS
    ),
    "fr": (
        _XKB_COMMON_HEADER
        + 'xkb_symbols "pinned_fr" {\n'
        + '    key <AE01> { type="TWO_LEVEL", symbols[Group1]=[ ampersand, 1 ] };\n'
        + '    key <AE02> { type="TWO_LEVEL", symbols[Group1]=[ eacute, 2 ] };\n'
        + '    key <AD01> { type="ALPHABETIC", symbols[Group1]=[ a, A ] };\n'
        + '    key <AD02> { type="ALPHABETIC", symbols[Group1]=[ z, Z ] };\n'
        + '    key <AD06> { type="ALPHABETIC", symbols[Group1]=[ y, Y ] };\n'
        + '    key <AC01> { type="ALPHABETIC", symbols[Group1]=[ q, Q ] };\n'
        + '    key <AB01> { type="ALPHABETIC", symbols[Group1]=[ w, W ] };\n'
        + '    key <AB09> { type="TWO_LEVEL", symbols[Group1]=[ colon, slash ] };\n'
        + '    key <AB10> { type="TWO_LEVEL", symbols[Group1]=[ exclam, section ] };\n'
        + _XKB_COMMON_MODS
    ),
}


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


def main():
    if len(sys.argv) < 3 or sys.argv[1] not in PINNED_KEYMAPS:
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

    # 3. Upload pinned deterministic XKB keymap over memfd
    km_bytes = PINNED_KEYMAPS[layout].encode("ascii") + b"\x00"
    fd = os.memfd_create("xkb-pinned", os.MFD_CLOEXEC)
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
