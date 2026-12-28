"""Signed distance, multi-channel and true-distance fields for polygon outlines.

The layout and value conventions follow the MTSDF evaluator in
``std/font/glyf.hydro``: row-major pixels sampled at pixel centres, one 8-bit
channel per field channel (1 for ``sdf``, 3 for ``msdf``, 4 for ``mtsdf`` with
the true Euclidean distance in the alpha channel).  A field value of 128 is the
outline itself, values above 128 are inside the shape and values below 128 are
outside.

The multi-channel channels use the Chlumsky edge coloring: each edge carries a
red/green/blue mask chosen so that corners never land on the same channel, each
channel holds the distance to its own edges, and edge perpendiculars extend
into corner wedges so the median of the three channels keeps corners sharp.
"""

from math import hypot, inf, isfinite, pi, sin

KINDS = {'sdf': 1, 'msdf': 3, 'mtsdf': 4}
RED, GREEN, YELLOW, BLUE, MAGENTA, CYAN, WHITE = 1, 2, 3, 4, 5, 6, 7
SOLID = (RED, GREEN, BLUE)
ANGLE_THRESHOLD = 3.0  # degrees; sharper corners separate edge colors


def channels(kind):
    """Channels per pixel emitted for a field kind."""
    if kind not in KINDS:
        raise ValueError(f'unknown field kind {kind!r}')
    return KINDS[kind]


def _size(value, name):
    if isinstance(value, bool) or not isinstance(value, int) or value < 0:
        raise ValueError(f'invalid {name} {value!r}')
    return value


def _range(distance):
    """Signed pixel range straddling zero as ``(low, high)``."""
    if isinstance(distance, (tuple, list)):
        if len(distance) != 2:
            raise ValueError('distance range needs two bounds')
        low, high = float(distance[0]), float(distance[1])
    else:
        low, high = -float(distance), float(distance)
    if not (isfinite(low) and isfinite(high) and low < 0.0 < high):
        raise ValueError(f'invalid distance range {distance!r}')
    return low, high


def _polygons(contours):
    result = []
    for contour in contours:
        points = []
        for point in contour:
            try:
                x, y = point
            except (TypeError, ValueError):
                raise ValueError('contour point must be an (x, y) pair') from None
            x, y = float(x), float(y)
            if not (isfinite(x) and isfinite(y)):
                raise ValueError('contour point is not finite')
            if not points or points[-1] != (x, y):
                points.append((x, y))
        if len(points) > 1 and points[0] == points[-1]:
            points.pop()
        if len(points) < 3:
            raise ValueError('contour needs at least three distinct points')
        result.append(points)
    return result


def _area(points):
    total = 0.0
    px, py = points[-1]
    for x, y in points:
        total += px * y - x * py
        px, py = x, y
    return total * 0.5


def _orient(polygons):
    """Flip all contours together so outer boundaries run counter-clockwise.

    Only the global convention is normalized, so the winding relation between
    contours (holes, overlapping contours) is preserved for the fill rule while
    every edge shares one inside-is-positive side convention.
    """
    if not polygons:
        return polygons
    if max((_area(points) for points in polygons), key=abs) > 0.0:
        for points in polygons:
            points.reverse()
    return polygons


def _bisector(px, py, qx, qy):
    x, y = px + qx, py + qy
    length = hypot(x, y)
    return (x / length, y / length) if length else (0.0, 0.0)


def _segments(polygons):
    """Build per-contour edge tables: start, offset, length and corner bisectors."""
    groups = []
    for points in polygons:
        raw = []
        n = len(points)
        for i in range(n):
            ax, ay = points[i]
            bx, by = points[(i + 1) % n]
            abx, aby = bx - ax, by - ay
            dab = abx * abx + aby * aby
            if not dab:
                continue
            length = hypot(abx, aby)
            raw.append([ax, ay, abx, aby, dab, 1.0 / length, abx / length, aby / length])
        m = len(raw)
        if m < 3:
            raise ValueError('contour needs at least three distinct edges')
        group = []
        for i, edge in enumerate(raw):
            prev, nxt = raw[i - 1], raw[(i + 1) % m]
            start = _bisector(prev[6], prev[7], edge[6], edge[7])
            end = _bisector(edge[6], edge[7], nxt[6], nxt[7])
            group.append(edge + [start[0], start[1], end[0], end[1], 0])
        groups.append(group)
    return groups


def _corner(a, b, threshold):
    return a[0] * b[0] + a[1] * b[1] <= 0.0 or abs(a[0] * b[1] - a[1] * b[0]) > threshold


def _switch(color):
    shifted = color << 1
    return (shifted | (shifted >> 3)) & 7


def _switch_banned(color, banned):
    combined = color & banned
    if combined in SOLID:
        return combined ^ 7
    return _switch(color)


def _trichotomy(position, count):
    return (3 * position + 1) // count - 1


def _color(groups, threshold):
    """Assign a channel mask to every edge of every contour."""
    color = CYAN
    for group in groups:
        n = len(group)
        dirs = [(edge[6], edge[7]) for edge in group]
        corners = [i for i in range(n) if _corner(dirs[i - 1], dirs[i], threshold)]
        if not corners:
            masks = [WHITE] * n
        elif len(corners) == 1:
            color = _switch(color)
            first = color
            color = _switch(color)
            palette = (first, WHITE, color)
            corner = corners[0]
            masks = [palette[1 + _trichotomy((i - corner) % n, n)] for i in range(n)]
        else:
            count = len(corners)
            spline = 0
            start = corners[0]
            color = _switch(color)
            initial = color
            masks = [0] * n
            for step in range(n):
                index = (start + step) % n
                if spline + 1 < count and corners[spline + 1] == index:
                    spline += 1
                    color = _switch_banned(color, initial if spline == count - 1 else 0)
                masks[index] = color
        for edge, mask in zip(group, masks):
            edge[12] = mask


def field(contours, width, height, kind, distance, evenodd=False):
    """Rasterize an ``'sdf'``, ``'msdf'`` or ``'mtsdf'`` field as raw bytes.

    ``contours`` is a sequence of closed polygons in pixel units, y down, each an
    ordered sequence of ``(x, y)`` points whose closing point is not repeated.
    The result is ``width * height`` row-major pixels with one 8-bit channel per
    field channel; ``distance`` is the pixel range mapped onto the field, either
    one number for a symmetric ``(-distance, +distance)`` spread or a
    ``(low, high)`` pair.  ``evenodd`` selects the even-odd fill rule instead of
    the default non-zero winding rule.
    """
    count = channels(kind)
    low, high = _range(distance)
    width = _size(width, 'width')
    height = _size(height, 'height')
    groups = _segments(_orient(_polygons(contours)))
    _color(groups, sin(ANGLE_THRESHOLD * pi / 180.0))
    edges = [edge for group in groups for edge in group]
    scale = 255.0 / (high - low)
    bias = -low * scale
    out = bytearray(width * height * count)
    for row in range(height):
        py = row + 0.5
        start = row * width * count
        for col in range(width):
            px = col + 0.5
            true_abs = inf
            winding = 0
            near = [None, None, None]
            near_param = [0.0, 0.0, 0.0]
            near_abs = [inf, inf, inf]
            near_dot = [0.0, 0.0, 0.0]
            near_val = [0.0, 0.0, 0.0]
            negative = [-inf, -inf, -inf]
            positive = [inf, inf, inf]
            for edge in edges:
                ax, ay, abx, aby, dab, inv, ux, uy, awx, awy, bwx, bwy, mask = edge
                apx = px - ax
                apy = py - ay
                cross = apx * aby - apy * abx
                by = ay + aby
                if ay <= py:
                    if by > py and cross > 0.0:
                        winding += 1
                elif by <= py and cross < 0.0:
                    winding -= 1
                param = (apx * abx + apy * aby) / dab
                if 0.0 < param < 1.0:
                    dist = cross * inv
                    dot = 0.0
                else:
                    if param > 0.5:
                        ex = ax + abx - px
                        ey = ay + aby - py
                    else:
                        ex = ax - px
                        ey = ay - py
                    span = hypot(ex, ey)
                    dist = span if cross >= 0.0 else -span
                    dot = abs((abx * ex + aby * ey) * inv / span) if span else 0.0
                magnitude = abs(dist)
                if magnitude < true_abs:
                    true_abs = magnitude
                if mask:
                    for channel in range(3):
                        if mask & (1 << channel) and (
                            magnitude < near_abs[channel]
                            or (magnitude == near_abs[channel] and dot < near_dot[channel])
                        ):
                            near_abs[channel] = magnitude
                            near_dot[channel] = dot
                            near_val[channel] = dist
                            near[channel] = edge
                            near_param[channel] = param
                    if apx * awx + apy * awy > 0.0 and apx * ux + apy * uy < 0.0:
                        perp = apx * uy - apy * ux
                        if abs(perp) < magnitude:
                            for channel in range(3):
                                if mask & (1 << channel):
                                    if perp <= 0.0:
                                        if perp > negative[channel]:
                                            negative[channel] = perp
                                    elif perp < positive[channel]:
                                        positive[channel] = perp
                    bpx = apx - abx
                    bpy = apy - aby
                    if -(bpx * bwx + bpy * bwy) > 0.0 and bpx * ux + bpy * uy > 0.0:
                        perp = bpx * uy - bpy * ux
                        if abs(perp) < magnitude:
                            for channel in range(3):
                                if mask & (1 << channel):
                                    if perp <= 0.0:
                                        if perp > negative[channel]:
                                            negative[channel] = perp
                                    elif perp < positive[channel]:
                                        positive[channel] = perp
            inside = (winding & 1) if evenodd else (winding != 0)
            sign = 1.0 if inside else -1.0
            offset = start + col * count
            if kind == 'sdf':
                value = sign * true_abs * scale + bias + 0.5
                out[offset] = 0 if value < 0.0 else 255 if value > 255.0 else int(value)
                continue
            if not edges:
                continue
            distances = []
            for channel in range(3):
                distance_value = near_val[channel]
                limit = near_abs[channel]
                low_side = -limit if -limit > negative[channel] else negative[channel]
                high_side = limit if limit < positive[channel] else positive[channel]
                resolved = low_side if distance_value < 0.0 else high_side
                edge = near[channel]
                if edge is not None:
                    ax, ay, abx, aby, dab, inv, ux, uy = edge[:8]
                    param = near_param[channel]
                    if param < 0.0:
                        aqx, aqy = px - ax, py - ay
                        if aqx * ux + aqy * uy < 0.0:
                            perp = aqx * uy - aqy * ux
                            if abs(perp) <= abs(resolved):
                                resolved = perp
                    elif param > 1.0:
                        bqx, bqy = px - ax - abx, py - ay - aby
                        if bqx * ux + bqy * uy > 0.0:
                            perp = bqx * uy - bqy * ux
                            if abs(perp) <= abs(resolved):
                                resolved = perp
                distances.append(resolved)
            # Preserve independent edge signs across corners. Flip the triplet
            # together if the fill rule disagrees with the local orientation.
            orientation = -1 if sorted(distances)[1] * sign < 0 else 1
            for channel, resolved in enumerate(distances):
                value = orientation * resolved * scale + bias + 0.5
                out[offset + channel] = 0 if value < 0.0 else 255 if value > 255.0 else int(value)
            if kind == 'mtsdf':
                value = sign * true_abs * scale + bias + 0.5
                out[offset + 3] = 0 if value < 0.0 else 255 if value > 255.0 else int(value)
    return bytes(out)
