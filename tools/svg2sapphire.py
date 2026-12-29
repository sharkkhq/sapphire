#!/usr/bin/env python3
"""tools/svg2sapphire.py — Zero-dependency SVG-to-SSAA coverage-mask generator for Sapphire.

Pure Python 3 standard library (zero Cairo / ImageMagick / Pillow / numpy deps).
Parses filled SVG geometry (<path>, <rect>, <circle>, <ellipse>, <polygon>, <polyline>,
<g transform/fill-rule>) including full W3C F.6.5/F.6.6 elliptical arcs, rasterizes with
per-element span-union NxN supersampled anti-aliasing (default 16x16), and emits a
standalone, PIC-safe, zero-relocation, contract-verified Layer 1 Sapphire `region text`
icon atlas compatible with `std/bifrost/ui2d_ops.hydro` (`IconDesc` + `icon_get`).

Usage:
  python3 tools/svg2sapphire.py -o icons.asm --prefix ui_icons --size 16x16 [--ssaa 16] [--inset 0] \\
      a.svg b.svg:11x11 c.svg:13x13:16
"""

from __future__ import annotations

import argparse
import math
import os
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from typing import List, Optional, Sequence, Tuple

Point = Tuple[float, float]
Matrix = Tuple[float, float, float, float, float, float]  # (a, b, c, d, e, f)
Edge = Tuple[float, float, float, float, int]  # (y0, y1, x0, inv_slope, dir)

IDENTITY: Matrix = (1.0, 0.0, 0.0, 1.0, 0.0, 0.0)
SKIP_TAGS = {"defs", "clipPath", "mask", "symbol", "title", "desc", "metadata", "style"}

_NUM_RE = re.compile(r"[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?")
_WS_COMMA_RE = re.compile(r"[\s,]*")


# ============================================================================
# 2D Affine Transform Helpers
# ============================================================================

def mat_mul(m1: Matrix, m2: Matrix) -> Matrix:
    a1, b1, c1, d1, e1, f1 = m1
    a2, b2, c2, d2, e2, f2 = m2
    return (
        a1 * a2 + c1 * b2,
        b1 * a2 + d1 * b2,
        a1 * c2 + c1 * d2,
        b1 * c2 + d1 * d2,
        a1 * e2 + c1 * f2 + e1,
        b1 * e2 + d1 * f2 + f1,
    )


def mat_apply(m: Matrix, x: float, y: float) -> Point:
    a, b, c, d, e, f = m
    return (a * x + c * y + e, b * x + d * y + f)


def parse_transform(spec: Optional[str]) -> Matrix:
    if not spec:
        return IDENTITY
    cur = IDENTITY
    for match in re.finditer(r"([a-zA-Z]+)\s*\(([^)]*)\)", spec):
        fn = match.group(1)
        args = [float(x) for x in _NUM_RE.findall(match.group(2))]
        m = IDENTITY
        if fn == "matrix" and len(args) == 6:
            m = (args[0], args[1], args[2], args[3], args[4], args[5])
        elif fn == "translate" and len(args) >= 1:
            tx = args[0]
            ty = args[1] if len(args) >= 2 else 0.0
            m = (1.0, 0.0, 0.0, 1.0, tx, ty)
        elif fn == "scale" and len(args) >= 1:
            sx = args[0]
            sy = args[1] if len(args) >= 2 else sx
            m = (sx, 0.0, 0.0, sy, 0.0, 0.0)
        elif fn == "rotate" and len(args) >= 1:
            ang = math.radians(args[0])
            ca, sa = math.cos(ang), math.sin(ang)
            if len(args) == 3:
                cx, cy = args[1], args[2]
                m = mat_mul(
                    mat_mul((1.0, 0.0, 0.0, 1.0, cx, cy), (ca, sa, -sa, ca, 0.0, 0.0)),
                    (1.0, 0.0, 0.0, 1.0, -cx, -cy),
                )
            else:
                m = (ca, sa, -sa, ca, 0.0, 0.0)
        elif fn == "skewX" and len(args) == 1:
            m = (1.0, 0.0, math.tan(math.radians(args[0])), 1.0, 0.0, 0.0)
        elif fn == "skewY" and len(args) == 1:
            m = (1.0, math.tan(math.radians(args[0])), 0.0, 1.0, 0.0, 0.0)
        cur = mat_mul(cur, m)
    return cur


# ============================================================================
# Adaptive Curve Flattening (in Destination Pixel Space)
# ============================================================================

def _flatten_cubic(
    p0: Point, p1: Point, p2: Point, p3: Point, out: List[Point], tol: float, depth: int = 0
) -> None:
    x0, y0 = p0
    x1, y1 = p1
    x2, y2 = p2
    x3, y3 = p3
    # Cheap L_inf flatness check (no sqrt)
    ux = abs(3.0 * x1 - 2.0 * x0 - x3)
    uy = abs(3.0 * y1 - 2.0 * y0 - y3)
    vx = abs(3.0 * x2 - x0 - 2.0 * x3)
    vy = abs(3.0 * y2 - y0 - 2.0 * y3)
    if max(ux, uy, vx, vy) <= 16.0 * tol or depth >= 12:
        out.append(p3)
        return
    m01 = ((x0 + x1) * 0.5, (y0 + y1) * 0.5)
    m12 = ((x1 + x2) * 0.5, (y1 + y2) * 0.5)
    m23 = ((x2 + x3) * 0.5, (y2 + y3) * 0.5)
    m012 = ((m01[0] + m12[0]) * 0.5, (m01[1] + m12[1]) * 0.5)
    m123 = ((m12[0] + m23[0]) * 0.5, (m12[1] + m23[1]) * 0.5)
    mid = ((m012[0] + m123[0]) * 0.5, (m012[1] + m123[1]) * 0.5)
    _flatten_cubic(p0, m01, m012, mid, out, tol, depth + 1)
    _flatten_cubic(mid, m123, m23, p3, out, tol, depth + 1)


def _flatten_quad(
    p0: Point, p1: Point, p2: Point, out: List[Point], tol: float, depth: int = 0
) -> None:
    # Degree-elevate to cubic for uniform flatness criterion
    c1 = (p0[0] + (2.0 / 3.0) * (p1[0] - p0[0]), p0[1] + (2.0 / 3.0) * (p1[1] - p0[1]))
    c2 = (p2[0] + (2.0 / 3.0) * (p1[0] - p2[0]), p2[1] + (2.0 / 3.0) * (p1[1] - p2[1]))
    _flatten_cubic(p0, c1, c2, p2, out, tol, depth)


def _flatten_arc(
    x1: float,
    y1: float,
    rx_in: float,
    ry_in: float,
    x_rot_deg: float,
    large_arc: int,
    sweep: int,
    x2: float,
    y2: float,
    xform: Matrix,
    out: List[Point],
    tol: float,
) -> None:
    """W3C SVG 1.1 Implementation Notes F.6.5 + F.6.6 elliptical arc conversion."""
    if x1 == x2 and y1 == y2:
        return
    rx = abs(rx_in)
    ry = abs(ry_in)
    if rx == 0.0 or ry == 0.0:
        out.append(mat_apply(xform, x2, y2))
        return

    phi = math.radians(x_rot_deg % 360.0)
    c_phi = math.cos(phi)
    s_phi = math.sin(phi)

    # F.6.5.1: rotated midpoint frame
    dx2 = (x1 - x2) * 0.5
    dy2 = (y1 - y2) * 0.5
    x1p = c_phi * dx2 + s_phi * dy2
    y1p = -s_phi * dx2 + c_phi * dy2

    # F.6.6.3: scale radii up if too small
    q = math.hypot(x1p / rx, y1p / ry)
    if q > 1.0:
        rx *= q
        ry *= q
        cxp = 0.0
        cyp = 0.0
    else:
        rx2 = rx * rx
        ry2 = ry * ry
        x1p2 = x1p * x1p
        y1p2 = y1p * y1p
        den = rx2 * y1p2 + ry2 * x1p2
        num = max(0.0, rx2 * ry2 - den)
        coef = math.sqrt(num / den) if den > 0.0 else 0.0
        if large_arc == sweep:
            coef = -coef
        cxp = coef * (rx * y1p / ry)
        cyp = coef * (-(ry * x1p / rx))

    # F.6.5.3: center in SVG coordinates
    cx = c_phi * cxp - s_phi * cyp + (x1 + x2) * 0.5
    cy = s_phi * cxp + c_phi * cyp + (y1 + y2) * 0.5

    # F.6.5.5-6: angles via atan2(cross, dot) — exact and domain-error-free
    ux = (x1p - cxp) / rx
    uy = (y1p - cyp) / ry
    vx = (-x1p - cxp) / rx
    vy = (-y1p - cyp) / ry

    theta1 = math.atan2(uy, ux)
    dtheta = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    if sweep == 0 and dtheta > 0.0:
        dtheta -= 2.0 * math.pi
    elif sweep == 1 and dtheta < 0.0:
        dtheta += 2.0 * math.pi

    # Estimate max destination radius for exact sagitta step count
    a, b, c, d, _, _ = xform
    s_scale = max(math.hypot(a, b), math.hypot(c, d))
    max_r_px = max(rx, ry) * max(s_scale, 1e-6)
    if max_r_px <= tol:
        steps = 4
    else:
        cos_val = max(-1.0, min(1.0, 1.0 - tol / max_r_px))
        step_ang = 2.0 * math.acos(cos_val)
        steps = max(4, min(512, int(math.ceil(abs(dtheta) / max(step_ang, 1e-4)))))

    for i in range(1, steps):
        ang = theta1 + dtheta * (i / steps)
        ca = math.cos(ang)
        sa = math.sin(ang)
        px = cx + c_phi * (rx * ca) - s_phi * (ry * sa)
        py = cy + s_phi * (rx * ca) + c_phi * (ry * sa)
        out.append(mat_apply(xform, px, py))
    # Pin final vertex strictly to parsed endpoint
    out.append(mat_apply(xform, x2, y2))


# ============================================================================
# Cursor-Based Strict SVG Path Parser
# ============================================================================

class _PathCursor:
    def __init__(self, d: str) -> None:
        self.d = d
        self.n = len(d)
        self.pos = 0

    def skip_ws(self) -> None:
        while self.pos < self.n and self.d[self.pos] in " \t\r\n":
            self.pos += 1

    def skip_sep(self) -> None:
        self.skip_ws()
        if self.pos < self.n and self.d[self.pos] == ",":
            self.pos += 1
            self.skip_ws()

    def eof(self) -> bool:
        self.skip_ws()
        return self.pos >= self.n

    def peek_cmd(self) -> Optional[str]:
        self.skip_ws()
        if self.pos < self.n and self.d[self.pos].isalpha():
            return self.d[self.pos]
        return None

    def read_cmd(self) -> str:
        self.skip_ws()
        if self.pos >= self.n or not self.d[self.pos].isalpha():
            raise ValueError(f"Expected SVG path command at offset {self.pos}")
        ch = self.d[self.pos]
        self.pos += 1
        return ch

    def has_number(self) -> bool:
        self.skip_sep()
        return self.pos < self.n and _NUM_RE.match(self.d, self.pos) is not None

    def read_number(self) -> float:
        self.skip_sep()
        m = _NUM_RE.match(self.d, self.pos)
        if not m:
            raise ValueError(f"Expected number in SVG path at offset {self.pos}: {self.d[self.pos:self.pos+16]!r}")
        self.pos = m.end()
        val = float(m.group(0))
        if not math.isfinite(val):
            raise ValueError(f"Non-finite number in SVG path at offset {m.start()}")
        return val

    def read_flag(self) -> int:
        self.skip_sep()
        if self.pos >= self.n or self.d[self.pos] not in ("0", "1"):
            raise ValueError(f"Expected arc flag ('0' or '1') at offset {self.pos}")
        flag = 1 if self.d[self.pos] == "1" else 0
        self.pos += 1
        return flag


def parse_path_to_contours(d: str, xform: Matrix, tol: float = 0.02) -> List[List[Point]]:
    cur = _PathCursor(d)
    contours: List[List[Point]] = []
    subpath: List[Point] = []

    cx, cy = 0.0, 0.0
    sx, sy = 0.0, 0.0
    last_ctrl_c: Optional[Point] = None
    last_ctrl_q: Optional[Point] = None
    prev_cmd = ""

    def flush_subpath() -> None:
        nonlocal subpath
        if len(subpath) >= 2:
            contours.append(subpath)
        subpath = []

    while not cur.eof():
        cmd = cur.read_cmd()
        if not contours and not subpath and prev_cmd == "" and cmd not in ("M", "m"):
            raise ValueError(f"SVG path must begin with M/m, got {cmd!r}")

        if cmd in ("Z", "z"):
            if subpath:
                start_px = mat_apply(xform, sx, sy)
                if subpath[-1] != start_px:
                    subpath.append(start_px)
                flush_subpath()
            cx, cy = sx, sy
            last_ctrl_c = None
            last_ctrl_q = None
            prev_cmd = cmd
            continue

        first_seg = True
        active_cmd = cmd
        while True:
            if not first_seg:
                if cur.peek_cmd() is not None or not cur.has_number():
                    break
                if cmd == "M":
                    active_cmd = "L"
                elif cmd == "m":
                    active_cmd = "l"
                else:
                    active_cmd = cmd
            first_seg = False

            if active_cmd in ("M", "m"):
                flush_subpath()
                nx = cur.read_number()
                ny = cur.read_number()
                if active_cmd == "m":
                    nx += cx
                    ny += cy
                cx, cy = nx, ny
                sx, sy = nx, ny
                subpath = [mat_apply(xform, cx, cy)]
                last_ctrl_c = None
                last_ctrl_q = None
                prev_cmd = active_cmd
            elif active_cmd in ("L", "l"):
                nx = cur.read_number()
                ny = cur.read_number()
                if active_cmd == "l":
                    nx += cx
                    ny += cy
                cx, cy = nx, ny
                subpath.append(mat_apply(xform, cx, cy))
                last_ctrl_c = None
                last_ctrl_q = None
                prev_cmd = active_cmd
            elif active_cmd in ("H", "h"):
                nx = cur.read_number()
                if active_cmd == "h":
                    nx += cx
                cx = nx
                subpath.append(mat_apply(xform, cx, cy))
                last_ctrl_c = None
                last_ctrl_q = None
                prev_cmd = active_cmd
            elif active_cmd in ("V", "v"):
                ny = cur.read_number()
                if active_cmd == "v":
                    ny += cy
                cy = ny
                subpath.append(mat_apply(xform, cx, cy))
                last_ctrl_c = None
                last_ctrl_q = None
                prev_cmd = active_cmd
            elif active_cmd in ("C", "c"):
                x1 = cur.read_number()
                y1 = cur.read_number()
                x2 = cur.read_number()
                y2 = cur.read_number()
                x3 = cur.read_number()
                y3 = cur.read_number()
                if active_cmd == "c":
                    x1 += cx; y1 += cy
                    x2 += cx; y2 += cy
                    x3 += cx; y3 += cy
                _flatten_cubic(
                    mat_apply(xform, cx, cy),
                    mat_apply(xform, x1, y1),
                    mat_apply(xform, x2, y2),
                    mat_apply(xform, x3, y3),
                    subpath,
                    tol,
                )
                last_ctrl_c = (x2, y2)
                last_ctrl_q = None
                cx, cy = x3, y3
                prev_cmd = active_cmd
            elif active_cmd in ("S", "s"):
                if prev_cmd in ("C", "c", "S", "s") and last_ctrl_c is not None:
                    x1 = 2.0 * cx - last_ctrl_c[0]
                    y1 = 2.0 * cy - last_ctrl_c[1]
                else:
                    x1, y1 = cx, cy
                x2 = cur.read_number()
                y2 = cur.read_number()
                x3 = cur.read_number()
                y3 = cur.read_number()
                if active_cmd == "s":
                    x2 += cx; y2 += cy
                    x3 += cx; y3 += cy
                _flatten_cubic(
                    mat_apply(xform, cx, cy),
                    mat_apply(xform, x1, y1),
                    mat_apply(xform, x2, y2),
                    mat_apply(xform, x3, y3),
                    subpath,
                    tol,
                )
                last_ctrl_c = (x2, y2)
                last_ctrl_q = None
                cx, cy = x3, y3
                prev_cmd = active_cmd
            elif active_cmd in ("Q", "q"):
                x1 = cur.read_number()
                y1 = cur.read_number()
                x2 = cur.read_number()
                y2 = cur.read_number()
                if active_cmd == "q":
                    x1 += cx; y1 += cy
                    x2 += cx; y2 += cy
                _flatten_quad(
                    mat_apply(xform, cx, cy),
                    mat_apply(xform, x1, y1),
                    mat_apply(xform, x2, y2),
                    subpath,
                    tol,
                )
                last_ctrl_q = (x1, y1)
                last_ctrl_c = None
                cx, cy = x2, y2
                prev_cmd = active_cmd
            elif active_cmd in ("T", "t"):
                if prev_cmd in ("Q", "q", "T", "t") and last_ctrl_q is not None:
                    x1 = 2.0 * cx - last_ctrl_q[0]
                    y1 = 2.0 * cy - last_ctrl_q[1]
                else:
                    x1, y1 = cx, cy
                x2 = cur.read_number()
                y2 = cur.read_number()
                if active_cmd == "t":
                    x2 += cx; y2 += cy
                _flatten_quad(
                    mat_apply(xform, cx, cy),
                    mat_apply(xform, x1, y1),
                    mat_apply(xform, x2, y2),
                    subpath,
                    tol,
                )
                last_ctrl_q = (x1, y1)
                last_ctrl_c = None
                cx, cy = x2, y2
                prev_cmd = active_cmd
            elif active_cmd in ("A", "a"):
                rx = cur.read_number()
                ry = cur.read_number()
                rot = cur.read_number()
                la = cur.read_flag()
                sw = cur.read_flag()
                nx = cur.read_number()
                ny = cur.read_number()
                if active_cmd == "a":
                    nx += cx
                    ny += cy
                _flatten_arc(cx, cy, rx, ry, rot, la, sw, nx, ny, xform, subpath, tol)
                cx, cy = nx, ny
                last_ctrl_c = None
                last_ctrl_q = None
                prev_cmd = active_cmd
            else:
                raise ValueError(f"Unsupported SVG path command {active_cmd!r}")

    flush_subpath()
    return contours


# ============================================================================
# SVG Document & Basic Shapes Loader
# ============================================================================

@dataclass
class ShapeLayer:
    edges: List[Edge]
    even_odd: bool


def _contours_to_edges(contours: List[List[Point]]) -> List[Edge]:
    edges: List[Edge] = []
    for pts in contours:
        n = len(pts)
        if n < 2:
            continue
        # Implicitly close contour for fill
        for i in range(n):
            x0, y0 = pts[i]
            x1, y1 = pts[(i + 1) % n]
            if y0 == y1:
                continue
            if y0 < y1:
                edges.append((y0, y1, x0, (x1 - x0) / (y1 - y0), 1))
            else:
                edges.append((y1, y0, x1, (x0 - x1) / (y0 - y1), -1))
    return edges


def _parse_style_prop(style: Optional[str], key: str) -> Optional[str]:
    if not style:
        return None
    for part in style.split(";"):
        if ":" in part:
            k, v = part.split(":", 1)
            if k.strip().lower() == key:
                return v.strip().lower()
    return None


def _parse_len(val: Optional[str], default: float = 0.0) -> float:
    if not val:
        return default
    m = _NUM_RE.match(val.strip())
    return float(m.group(0)) if m else default


def _parse_svg_layers(
    svg_text: str, width: int, height: int, inset: float = 0.0
) -> List[ShapeLayer]:
    root = ET.fromstring(svg_text)

    # Determine viewBox
    vb_attr = root.attrib.get("viewBox")
    if vb_attr:
        vb = [float(x) for x in _NUM_RE.findall(vb_attr)]
        if len(vb) != 4:
            raise ValueError(f"Invalid viewBox: {vb_attr!r}")
        vx, vy, vw, vh = vb
    else:
        vx, vy = 0.0, 0.0
        vw = _parse_len(root.attrib.get("width"), float(width))
        vh = _parse_len(root.attrib.get("height"), float(height))

    vx += inset
    vy += inset
    vw -= 2.0 * inset
    vh -= 2.0 * inset
    if vw <= 0.0 or vh <= 0.0:
        raise ValueError(f"Invalid SVG viewBox after inset={inset}: ({vx}, {vy}, {vw}, {vh})")

    # Uniform xMidYMid meet mapping into [0, width] x [0, height]
    scale = min(width / vw, height / vh)
    ox = (width - vw * scale) * 0.5 - vx * scale
    oy = (height - vh * scale) * 0.5 - vy * scale
    base_xform: Matrix = (scale, 0.0, 0.0, scale, ox, oy)

    layers: List[ShapeLayer] = []

    def walk(elem: ET.Element, xform: Matrix, fill_rule: str, fill_val: str) -> None:
        tag = elem.tag.rsplit("}", 1)[-1]
        if tag in SKIP_TAGS:
            return
        local_xf = mat_mul(xform, parse_transform(elem.attrib.get("transform")))
        style = elem.attrib.get("style")
        fr = elem.attrib.get("fill-rule") or _parse_style_prop(style, "fill-rule") or fill_rule
        fv = elem.attrib.get("fill") or _parse_style_prop(style, "fill") or fill_val
        fv_l = fv.strip().lower()
        fr_l = fr.strip().lower()

        contours: List[List[Point]] = []
        if fv_l != "none":
            if tag == "path":
                d = elem.attrib.get("d", "")
                if d.strip():
                    contours = parse_path_to_contours(d, local_xf)
            elif tag == "rect":
                rx_x = _parse_len(elem.attrib.get("x"), 0.0)
                ry_y = _parse_len(elem.attrib.get("y"), 0.0)
                rw = _parse_len(elem.attrib.get("width"), 0.0)
                rh = _parse_len(elem.attrib.get("height"), 0.0)
                if rw > 0.0 and rh > 0.0:
                    has_rx = "rx" in elem.attrib
                    has_ry = "ry" in elem.attrib
                    rx = _parse_len(elem.attrib.get("rx"), 0.0)
                    ry = _parse_len(elem.attrib.get("ry"), 0.0)
                    if has_rx and not has_ry:
                        ry = rx
                    elif has_ry and not has_rx:
                        rx = ry
                    rx = min(max(rx, 0.0), rw * 0.5)
                    ry = min(max(ry, 0.0), rh * 0.5)
                    if rx == 0.0 or ry == 0.0:
                        d = f"M{rx_x} {ry_y}h{rw}v{rh}h{-rw}Z"
                    else:
                        d = (
                            f"M{rx_x + rx} {ry_y}"
                            f"H{rx_x + rw - rx}"
                            f"A{rx} {ry} 0 0 1 {rx_x + rw} {ry_y + ry}"
                            f"V{ry_y + rh - ry}"
                            f"A{rx} {ry} 0 0 1 {rx_x + rw - rx} {ry_y + rh}"
                            f"H{rx_x + rx}"
                            f"A{rx} {ry} 0 0 1 {rx_x} {ry_y + rh - ry}"
                            f"V{ry_y + ry}"
                            f"A{rx} {ry} 0 0 1 {rx_x + rx} {ry_y}Z"
                        )
                    contours = parse_path_to_contours(d, local_xf)
            elif tag == "circle":
                cx = _parse_len(elem.attrib.get("cx"), 0.0)
                cy = _parse_len(elem.attrib.get("cy"), 0.0)
                r = _parse_len(elem.attrib.get("r"), 0.0)
                if r > 0.0:
                    d = f"M{cx - r} {cy}A{r} {r} 0 1 0 {cx + r} {cy}A{r} {r} 0 1 0 {cx - r} {cy}Z"
                    contours = parse_path_to_contours(d, local_xf)
            elif tag == "ellipse":
                cx = _parse_len(elem.attrib.get("cx"), 0.0)
                cy = _parse_len(elem.attrib.get("cy"), 0.0)
                rx = _parse_len(elem.attrib.get("rx"), 0.0)
                ry = _parse_len(elem.attrib.get("ry"), 0.0)
                if rx > 0.0 and ry > 0.0:
                    d = f"M{cx - rx} {cy}A{rx} {ry} 0 1 0 {cx + rx} {cy}A{rx} {ry} 0 1 0 {cx - rx} {cy}Z"
                    contours = parse_path_to_contours(d, local_xf)
            elif tag in ("polygon", "polyline"):
                nums = [float(x) for x in _NUM_RE.findall(elem.attrib.get("points", ""))]
                if len(nums) % 2 != 0:
                    raise ValueError(f"Odd coordinate count in <{tag}> points")
                if len(nums) >= 6:
                    pts = [mat_apply(local_xf, nums[i], nums[i + 1]) for i in range(0, len(nums), 2)]
                    contours = [pts]

        if contours:
            edges = _contours_to_edges(contours)
            if edges:
                layers.append(ShapeLayer(edges=edges, even_odd=(fr_l == "evenodd")))

        for child in elem:
            walk(child, local_xf, fr_l, fv_l)

    walk(root, base_xform, "nonzero", "black")
    return layers


# ============================================================================
# Fast Per-Element Scanline Span-Union SSAA Rasterizer
# ============================================================================

def _layer_spans_at_y(layer: ShapeLayer, y: float) -> List[Tuple[float, float]]:
    crossings: List[Tuple[float, int]] = []
    for y0, y1, x0, inv_slope, d in layer.edges:
        if y0 <= y < y1:
            crossings.append((x0 + (y - y0) * inv_slope, d))
    if len(crossings) < 2:
        return []
    crossings.sort(key=lambda item: item[0])

    spans: List[Tuple[float, float]] = []
    if layer.even_odd:
        inside = False
        start_x = 0.0
        i = 0
        nc = len(crossings)
        while i < nc:
            x = crossings[i][0]
            j = i + 1
            while j < nc and crossings[j][0] == x:
                j += 1
            if (j - i) & 1:
                if not inside:
                    start_x = x
                    inside = True
                else:
                    if x > start_x:
                        spans.append((start_x, x))
                    inside = False
            i = j
    else:
        winding = 0
        start_x = 0.0
        i = 0
        nc = len(crossings)
        while i < nc:
            x = crossings[i][0]
            dw = crossings[i][1]
            j = i + 1
            while j < nc and crossings[j][0] == x:
                dw += crossings[j][1]
                j += 1
            prev_w = winding
            winding += dw
            if prev_w == 0 and winding != 0:
                start_x = x
            elif prev_w != 0 and winding == 0:
                if x > start_x:
                    spans.append((start_x, x))
            i = j
    return spans


def _merge_intervals(spans: List[Tuple[float, float]]) -> List[Tuple[float, float]]:
    if len(spans) <= 1:
        return spans
    spans.sort(key=lambda s: s[0])
    merged: List[Tuple[float, float]] = [spans[0]]
    for lo, hi in spans[1:]:
        prev_lo, prev_hi = merged[-1]
        if lo <= prev_hi:
            if hi > prev_hi:
                merged[-1] = (prev_lo, hi)
        else:
            merged.append((lo, hi))
    return merged


def rasterize_svg(
    svg_text: str, width: int, height: int, ssaa: int = 16, inset: float = 0.0
) -> bytes:
    if width <= 0 or width > 65535 or height <= 0 or height > 65535:
        raise ValueError(f"Dimensions must be in 1..65535, got {width}x{height}")
    if ssaa <= 0 or ssaa > 64:
        raise ValueError(f"SSAA factor must be in 1..64, got {ssaa}")

    layers = _parse_svg_layers(svg_text, width, height, inset=inset)
    total_sub = ssaa * ssaa
    half_sub = total_sub >> 1
    out = bytearray(width * height)
    if not layers:
        return bytes(out)

    max_sx = width * ssaa
    for py in range(height):
        row_hits = [0] * width
        for sy in range(ssaa):
            y = py + (sy + 0.5) / ssaa
            all_spans: List[Tuple[float, float]] = []
            for layer in layers:
                all_spans.extend(_layer_spans_at_y(layer, y))
            if not all_spans:
                continue
            for xl, xr in _merge_intervals(all_spans):
                s_lo = max(0, math.ceil(xl * ssaa - 0.5))
                s_hi = min(max_sx, math.ceil(xr * ssaa - 0.5))
                if s_lo >= s_hi:
                    continue
                px_l = s_lo // ssaa
                px_r = (s_hi - 1) // ssaa
                if px_l == px_r:
                    row_hits[px_l] += s_hi - s_lo
                else:
                    row_hits[px_l] += (px_l + 1) * ssaa - s_lo
                    for px in range(px_l + 1, px_r):
                        row_hits[px] += ssaa
                    row_hits[px_r] += s_hi - px_r * ssaa

        row_off = py * width
        for px in range(width):
            h = row_hits[px]
            if h:
                out[row_off + px] = (h * 255 + half_sub) // total_sub

    return bytes(out)


# ============================================================================
# Sapphire Layer 1 PIC-Safe Atlas Code Generator
# ============================================================================

@dataclass
class IconEntry:
    ident: str
    width: int
    height: int
    cov: bytes


def _sanitize_ident(name: str) -> str:
    s = re.sub(r"[^a-zA-Z0-9_]", "_", name)
    if not s or s[0].isdigit():
        s = "ico_" + s
    return s


def emit_sapphire_atlas(prefix: str, icons: Sequence[IconEntry]) -> str:
    pfx = _sanitize_ident(prefix)
    pfx_up = pfx.upper()

    # Validate total payload offset fits u32
    est_off = len(icons) * 8
    for ic in icons:
        if est_off > 0xFFFFFFFF:
            raise ValueError("Icon atlas exceeds 4 GiB u32 offset limit")
        est_off += len(ic.cov)

    lines: List[str] = [
        f"// Generated by tools/svg2sapphire.py — Layer 1 PIC-safe 8-bit SSAA icon atlas",
        f"// Icons: {len(icons)} | Zero writable globals | Zero relocations | 0 bytes on import",
        "// Bifrost: std/bifrost/ui2d_ops.hydro: IconDesc / icon_get",
        "",
        "if_arch x86",
        "    bits 64",
        "end",
        "",
        f"{pfx_up}_COUNT = {len(icons)}",
    ]
    for idx, ic in enumerate(icons):
        lines.append(f"{pfx_up}_ID_{ic.ident.upper()} = {idx}")

    lines.extend([
        "",
        f"// hydro: function {pfx}_table_info(): (*const u8, u32)",
        f"contract {pfx}_table_info",
        "    inputs    none",
        "    outputs   abi.ret0, abi.ret1",
        "    clobbers  none",
        "    stack_max 0",
        "    stack_net 0",
        "end",
        "",
        "region text, align=16",
        "",
        f"// {pfx}_table_info() -> (ret0=&{pfx}_table, ret1={pfx_up}_COUNT)",
        f"// Placed immediately before {pfx}_table so addr.near stays in +-1 MiB range on AArch64.",
        f"{pfx}_table_info:",
        "    do",
        "        let r_tbl @ abi.ret0, r_cnt @ abi.ret1",
        f"        addr.near @r_tbl, {pfx}_table",
        f"        movi @r_cnt, {pfx_up}_COUNT",
        "        ret",
        "    end",
        "",
        "align 8",
        f"{pfx}_table:",
    ])

    for ic in icons:
        lines.append(f"    dword .cov_{ic.ident} - {pfx}_table")
        lines.append(f"    word  {ic.width}, {ic.height}")

    for ic in icons:
        lines.append(f".cov_{ic.ident}:")
        cov = ic.cov
        for off in range(0, len(cov), 16):
            chunk = cov[off : off + 16]
            hex_vals = ", ".join(f"0x{b:02x}" for b in chunk)
            lines.append(f"    byte {hex_vals}")

    lines.extend([
        "align 4",
        "end",
        "",
    ])
    return "\n".join(lines)


def _parse_size(spec: str) -> Tuple[int, int]:
    m = re.fullmatch(r"(\d+)[xX](\d+)", spec.strip())
    if not m:
        raise ValueError(f"Expected WxH size spec, got {spec!r}")
    return int(m.group(1)), int(m.group(2))


def _parse_input_spec(
    spec: str, default_w: int, default_h: int, default_inset: float
) -> Tuple[str, int, int, float]:
    # Support: path.svg  |  path.svg:WxH  |  path.svg:WxH:inset
    parts = spec.rsplit(":", 2)
    if len(parts) == 3 and re.fullmatch(r"\d+[xX]\d+", parts[1]):
        w, h = _parse_size(parts[1])
        return parts[0], w, h, float(parts[2])
    parts2 = spec.rsplit(":", 1)
    if len(parts2) == 2 and re.fullmatch(r"\d+[xX]\d+", parts2[1]):
        w, h = _parse_size(parts2[1])
        return parts2[0], w, h, default_inset
    return spec, default_w, default_h, default_inset


def main(argv: Optional[Sequence[str]] = None) -> int:
    ap = argparse.ArgumentParser(
        description="Rasterize SVG icons into a freestanding PIC-safe Sapphire coverage-mask atlas."
    )
    ap.add_argument("inputs", nargs="+", help="SVG files (optionally path.svg:WxH or path.svg:WxH:inset)")
    ap.add_argument("-o", "--out", required=True, help="Output .asm file path")
    ap.add_argument("--prefix", default="icons", help="Symbol prefix for table/constants (default: icons)")
    ap.add_argument("--size", default="16x16", help="Default WxH pixel dimensions (default: 16x16)")
    ap.add_argument("--ssaa", type=int, default=16, help="Supersampling factor NxN (default: 16)")
    ap.add_argument("--inset", type=float, default=0.0, help="Default viewBox inset crop in SVG units (default: 0)")
    args = ap.parse_args(argv)

    def_w, def_h = _parse_size(args.size)
    icons: List[IconEntry] = []
    seen: set[str] = set()

    for raw in args.inputs:
        path, w, h, inset = _parse_input_spec(raw, def_w, def_h, args.inset)
        stem = os.path.splitext(os.path.basename(path))[0]
        ident = _sanitize_ident(stem)
        if ident in seen:
            raise ValueError(f"Duplicate icon identifier {ident!r} (from {path})")
        seen.add(ident)
        with open(path, "r", encoding="utf-8") as fh:
            svg_text = fh.read()
        cov = rasterize_svg(svg_text, w, h, ssaa=args.ssaa, inset=inset)
        icons.append(IconEntry(ident=ident, width=w, height=h, cov=cov))

    asm = emit_sapphire_atlas(args.prefix, icons)
    out_dir = os.path.dirname(os.path.abspath(args.out))
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write(asm)
    return 0


if __name__ == "__main__":
    sys.exit(main())
