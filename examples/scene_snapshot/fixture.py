#!/usr/bin/env python3
"""Independent LSHT writer/reference validator; emits conformance data for the test harness."""

import hashlib
import math
import pathlib
import struct
import sys

MAGIC = 0x5448534C
FOG, AMBIENT = 1, 2
HIGHLIGHTS, SHADOWS, SKY = 1, 2, 4
ERR_LENGTH, ERR_VERSION, ERR_FLAGS, ERR_RESERVED, ERR_FIELD = -1, -2, -3, -4, -5
STRIDE = 480
SEED = (11, 12, 13, 0, 0, 1, 1, 21, 22, 23, 24, 25, 26, 31, 32, 33, 34, 35, 36, 37,
        41, 42, 43, 44, 45, 51, 52, 53, 54, 55, 56, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 0, 0)


def f32(value):
    return struct.unpack('<f', struct.pack('<f', value))[0]


def put(data, off, value):
    struct.pack_into('<f', data, off, value)


def word(data, off, value):
    struct.pack_into('<I', data, off, value)


def half(data, off, value):
    struct.pack_into('<H', data, off, value)


def vector(data, off, values):
    struct.pack_into('<3f', data, off, *values)


def floats(data, off, count):
    return struct.unpack_from('<' + 'f' * count, data, off)


def u32(data, off):
    return struct.unpack_from('<I', data, off)[0]


def u16(data, off):
    return struct.unpack_from('<H', data, off)[0]


def record(version=2, flags=3, mask=7):
    data = bytearray(128 if version == 1 else 288)
    word(data, 0, MAGIC)
    half(data, 4, version)
    half(data, 6, len(data))
    word(data, 8, flags)
    word(data, 12, mask)
    vector(data, 16, (1.5, -2.25, 3.75))
    vector(data, 28, (0, 0, -1))
    put(data, 40, 1.25)
    if flags & FOG:
        vector(data, 48, (0.25, 0.5, 0.75)); put(data, 60, 0.125); put(data, 64, 2); put(data, 68, 20)
    if flags & AMBIENT:
        vector(data, 80, (0, 1, 0)); vector(data, 92, (1, 0.75, 0.5)); put(data, 104, 2)
    if version == 2:
        if mask & HIGHLIGHTS:
            vector(data, 128, (1, 0.5, 0.25)); put(data, 140, 3); put(data, 144, 8)
        if mask & SHADOWS:
            vector(data, 176, (0, -1, 0)); put(data, 188, 0.75); put(data, 192, 0.01); put(data, 196, 0.02)
        if mask & SKY:
            vector(data, 224, (0.1, 0.2, 0.3)); vector(data, 236, (0.4, 0.5, 0.6))
            vector(data, 248, (0.7, 0.8, 0.9)); put(data, 260, 1.5)
    return data


def finite(value):
    return math.isfinite(value)


def color(values):
    return all(finite(v) and v >= 0 for v in values)


def nonnegative(value):
    return finite(value) and value >= 0


def direction(values):
    return all(finite(v) for v in values) and max(abs(v) for v in values) >= f32(1e-6)


def validate(data):
    if len(data) < 16:
        return ERR_LENGTH, None
    version = u16(data, 4)
    if version not in (1, 2):
        return ERR_VERSION, None
    if len(data) != (128 if version == 1 else 288):
        return ERR_LENGTH, None
    if u32(data, 0) != MAGIC:
        return ERR_VERSION, None
    if u16(data, 6) != len(data):
        return ERR_LENGTH, None
    flags, mask = u32(data, 8), u32(data, 12)
    if flags & ~3 or mask & ~7 or (version == 1 and mask):
        return ERR_FLAGS, None
    ranges = [(44, 48), (72, 80), (108, 128)]
    if version == 2:
        ranges += [(148, 176), (200, 224), (264, 288)]
    if any(any(data[a:b]) for a, b in ranges):
        return ERR_RESERVED, None
    camera = floats(data, 16, 7)
    if not all(finite(v) for v in camera[:3]) or not direction(camera[3:6]) or not finite(camera[6]) or not 0 < camera[6] < math.pi:
        return ERR_FIELD, None
    groups = {}
    if flags & FOG:
        fog = floats(data, 48, 6)
        if not color(fog[:3]) or not all(nonnegative(v) for v in fog[3:]) or fog[5] < fog[4]:
            return ERR_FIELD, None
        groups['fog'] = fog
    if flags & AMBIENT:
        ambient = floats(data, 80, 3) + floats(data, 92, 4)
        if not direction(ambient[:3]) or not color(ambient[3:6]) or not nonnegative(ambient[6]):
            return ERR_FIELD, None
        groups['ambient'] = ambient
    if mask & HIGHLIGHTS:
        highlights = floats(data, 128, 5)
        if not color(highlights[:3]) or not all(nonnegative(v) for v in highlights[3:]):
            return ERR_FIELD, None
        groups['highlights'] = highlights
    if mask & SHADOWS:
        shadows = floats(data, 176, 6)
        if not direction(shadows[:3]) or not all(nonnegative(v) for v in shadows[3:]):
            return ERR_FIELD, None
        groups['shadows'] = shadows
    if mask & SKY:
        sky = floats(data, 224, 10)
        if not all(color(sky[i:i + 3]) for i in (0, 3, 6)) or not nonnegative(sky[9]):
            return ERR_FIELD, None
        groups['sky'] = sky
    return 0, (camera, flags, mask, groups)


def merge(seed, parsed):
    camera, flags, mask, groups = parsed
    out = list(seed)
    out[:7] = camera
    for name, offset in [('fog', 7), ('ambient', 13), ('highlights', 20), ('shadows', 25), ('sky', 31)]:
        if name in groups:
            out[offset:offset + len(groups[name])] = groups[name]
    out[41] = int(seed[41]) | flags
    out[42] = int(seed[42]) | mask
    return out


def seed_bytes():
    return struct.pack('<41f2I', *SEED)


def fixtures():
    cases = []

    def add(name, data, expected=0):
        cases.append((name, data, expected))

    def changed(name, data, off, value, expected=ERR_FIELD, kind='f'):
        data = bytearray(data)
        if kind == 'f': put(data, off, value)
        elif kind == 'u': word(data, off, value)
        elif kind == 'h': half(data, off, value)
        elif kind == 'b': data[off] = value
        add(name, data, expected)

    v1 = record(1, 3, 0)
    v2 = record()
    add('v1_golden', v1)
    add('v2_golden', v2)
    add('v1_camera', record(1, 0, 0))
    add('v2_camera', record(2, 0, 0))
    add('v1_fog', record(1, FOG, 0))
    add('v2_ambient_shadows', record(2, AMBIENT, SHADOWS))
    add('v2_highlights_sky', record(2, 0, HIGHLIGHTS | SKY))
    zeros = record()
    for off in (48, 52, 56, 60, 64, 68, 92, 96, 100, 104, 128, 132, 136, 140, 144, 188, 192, 196, 224, 228, 232, 236, 240, 244, 248, 252, 256, 260):
        put(zeros, off, 0)
    add('explicit_zero', zeros)
    absent = record(2, 0, 0)
    for off in (48, 80, 128, 176, 224): put(absent, off, math.nan)
    put(absent, 60, math.inf)
    add('absent_nonfinite', absent)
    changed('reserved_v2_prefix', v2, 47, 1, ERR_RESERVED, 'b')
    changed('fov_below_pi', v1, 40, 3.1415925, 0)
    threshold = bytearray(v1); vector(threshold, 28, (1e-6, 0, 0)); add('direction_threshold', threshold)
    huge = bytearray(v1)
    vector(huge, 28, (f32(3.4e38), f32(-3.4e38), f32(3.4e38)))
    add('direction_huge', huge)
    changed('version_unknown', v1, 4, 3, ERR_VERSION, 'h')
    changed('magic', v1, 0, 0, ERR_VERSION, 'u')
    changed('v1_length_header', v1, 6, 288, ERR_LENGTH, 'h')
    changed('v2_length_header', v2, 6, 128, ERR_LENGTH, 'h')
    add('v1_truncated', v1[:-1], ERR_LENGTH)
    add('v2_truncated_extension', v2[:-1], ERR_LENGTH)
    add('v2_prefix_only', v2[:128], ERR_LENGTH)
    add('short_header', v1[:15], ERR_LENGTH)
    changed('unknown_flags', v1, 8, 4, ERR_FLAGS, 'u')
    changed('unknown_mask', v2, 12, 8, ERR_FLAGS, 'u')
    changed('v1_mask', v1, 12, 1, ERR_FLAGS, 'u')
    for off in (44, 47, 72, 79, 108, 127):
        changed('reserved_v1_' + str(off), v1, off, 1, ERR_RESERVED, 'b')
    for off in (148, 175, 200, 223, 264, 287):
        changed('reserved_v2_' + str(off), v2, off, 1, ERR_RESERVED, 'b')
    changed('reserved_absent', record(2, 0, 0), 264, 1, ERR_RESERVED, 'b')
    for name, vals in [('zero', (0, 0, 0)), ('tiny', (1e-7, -1e-7, 0)), ('nan', (math.nan, 0, 1)), ('infinity', (0, math.inf, 0))]:
        bad = bytearray(v1); vector(bad, 28, vals); add('forward_' + name, bad, ERR_FIELD)
    for name, value in [('zero', 0), ('negative', -1), ('pi', math.pi), ('above_pi', 3.2), ('nan', math.nan), ('inf', math.inf)]:
        changed('fov_' + name, v1, 40, value)
    changed('eye_nan', v1, 20, math.nan)
    changed('eye_inf', v1, 24, -math.inf)
    changed('fog_color_nan', v1, 48, math.nan)
    changed('fog_negative', v1, 60, -1)
    changed('fog_reversed', v1, 68, 1)
    changed('ambient_direction_zero', v1, 84, 0)
    changed('ambient_color_inf', v1, 100, math.inf)
    changed('ambient_intensity_nan', v1, 104, math.nan)
    changed('highlights_exponent_nan', v2, 144, math.nan)
    changed('highlights_color_negative', v2, 136, -1)
    changed('shadows_bias_inf', v2, 192, math.inf)
    changed('shadows_direction_nan', v2, 180, math.nan)
    changed('sky_color_nan', v2, 256, math.nan)
    changed('sky_negative', v2, 260, -1)
    bad_last = bytearray(v2)
    vector(bad_last, 16, (9, 8, 7)); put(bad_last, 60, 99); put(bad_last, 104, 88)
    put(bad_last, 140, 77); put(bad_last, 188, 66); put(bad_last, 260, math.nan)
    add('bad_last_field_atomic', bad_last, ERR_FIELD)
    return cases


def write(directory):
    path = pathlib.Path(directory)
    path.mkdir(parents=True, exist_ok=True)
    cases = fixtures()
    seed = seed_bytes()
    (path / 'seed.bin').write_bytes(seed)
    blob = bytearray()
    for name, data, expected in cases:
        (path / (name + '.bin')).write_bytes(data)
        status, parsed = validate((path / (name + '.bin')).read_bytes())
        if status != expected:
            raise AssertionError((name, status, expected))
        state = merge(SEED, parsed) if status == 0 else SEED
        packed = struct.pack('<41f2I', *state) if status == 0 else seed
        row = bytearray(STRIDE)
        struct.pack_into('<Ii', row, 0, len(data), status)
        row[8:8 + len(data)] = data
        row[296:468] = packed
        blob.extend(row)
    (path / 'fixtures.bin').write_bytes(blob)
    (path / 'count').write_text(str(len(cases)) + '\n')
    (path / 'names').write_text('\n'.join(name for name, _, _ in cases) + '\n')
    hashes = {name: hashlib.sha256(data).hexdigest() for name, data, _ in cases if name.endswith('_golden')}
    assert hashes == {'v1_golden': '6ff0f5c4bc87896075ba8ce5b493f563758074f8f878b4fddee2559eba8326e8', 'v2_golden': '62730b9a2b05862ecc20a7d6ad8abf11c6707038873189f83d6b87aad55e93ca'}, hashes


if __name__ == '__main__':
    if len(sys.argv) == 2:
        write(sys.argv[1])
    else:
        raise SystemExit('usage: fixture.py OUTPUT_DIRECTORY')
