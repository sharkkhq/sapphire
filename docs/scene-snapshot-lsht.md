# LSHT scene snapshot (v1/v2)

`std/scene/snapshot.hydro` is a freestanding, reusable camera/environment snapshot
example, not a pack format or a game loader. Import it directly as
`import "std/scene/snapshot.hydro" as snapshot`. The only public operation is
`decode(src: *const u8, len: usize, dst: *Snapshot): i32`; it returns `OK` (0)
or a negative error. The caller owns both buffers and initializes the destination
before use; source and destination must not overlap. No bytes are emitted on import;
callers emit `snapshot.text`. The module does not allocate or perform I/O.

## Wire format

All integers and IEEE-754 binary32 floats are little-endian. Offsets are explicit
byte offsets, not host struct offsets. A record is exactly 128 bytes for v1 or
288 bytes for v2, with no trailing bytes. v2 has the identical 128-byte v1 prefix
layout, including the same camera and base-group offsets. The header's stored
length must equal the actual supplied length; the version selects the exact length.

| Offset | Width | Meaning |
| --- | --- | --- |
| 0 | 4 | Magic `0x5448534c` (`4c 53 48 54`, ASCII `LSHT`) |
| 4 | 2 | Version `1` or `2` |
| 6 | 2 | Record length `128` or `288` |
| 8 | 4 | v1/v2 flags: bit 0 fog, bit 1 directional ambient; all others zero |
| 12 | 4 | v2 extension mask: bit 0 highlights, bit 1 shadows, bit 2 sky; all others zero; must be zero in v1 |
| 16 | 12 | Camera eye XYZ, `f32` each |
| 28 | 12 | Camera forward XYZ, `f32` each |
| 40 | 4 | Camera vertical FOV, `f32` radians |
| 44 | 4 | Reserved, must be zero |
| 48 | 12 | Fog RGB, `f32` each |
| 60 | 4 | Fog density, `f32` |
| 64 | 4 | Fog start distance, `f32` |
| 68 | 4 | Fog stop distance, `f32` |
| 72 | 8 | Reserved, must be zero |
| 80 | 12 | Directional ambient direction XYZ, `f32` each |
| 92 | 12 | Directional ambient RGB, `f32` each |
| 104 | 4 | Directional ambient intensity, `f32` |
| 108 | 20 | Reserved, must be zero |
| 128 | 12 | Highlights RGB, `f32` each |
| 140 | 4 | Highlights intensity, `f32` |
| 144 | 4 | Highlights exponent, `f32` |
| 148 | 28 | Reserved, must be zero |
| 176 | 12 | Shadows direction XYZ, `f32` each |
| 188 | 4 | Shadows strength, `f32` |
| 192 | 4 | Shadows bias, `f32` |
| 196 | 4 | Shadows normal bias, `f32` |
| 200 | 24 | Reserved, must be zero |
| 224 | 12 | Sky top RGB, `f32` each |
| 236 | 12 | Sky horizon RGB, `f32` each |
| 248 | 12 | Sky bottom RGB, `f32` each |
| 260 | 4 | Sky intensity, `f32` |
| 264 | 24 | Reserved, must be zero |

## Semantics and version policy

- Camera is always present. XYZ is a right-handed world-space convention: +Y up,
  +Z forward in the world basis, +X right. Camera forward is a view direction,
  not a target point, and is stored as supplied (not normalized). Eye positions,
  fog start/stop, and shadow bias/normal bias are in world units; density is
  inverse world units. Ambient and shadow directions are vectors **toward** the
  light, not light-to-surface rays. The reader does not interpret colors as
  sRGB: RGB and intensities are linear, nonnegative, and not clamped to 1.
  Highlights exponent is dimensionless; zero is valid. Fog start/stop are
  inclusive and stop must be at least start. Fog density, ambient/highlights/sky
  intensity, and shadow strength are zero to disable their respective effect.
  Shadow strength is a dimensionless nonnegative value (not clamped to 1).
- Every active float must be finite: NaN and either infinity are invalid.
  Direction vectors must have at least one component with absolute value at
  least `f32(1e-6)`; this max-component norm avoids overflow and treats tiny
  directions as degenerate. The rule also applies to present ambient/shadow
  directions, even when their intensity/strength is zero. FOV is strictly
  between zero and mathematical pi in radians; it is compared in `f64` to avoid
  rounding pi up to `f32`. Consequently the nearest `f32` to pi (`3.1415927`)
  is rejected, while `3.1415925` is accepted.
- Base flags select presence in **both** versions. The v2 mask selects presence
  of extension groups. The extension must exist in full even when mask is zero.
  v1 cannot carry a nonzero extension mask. Inactive group payloads are ignored,
  including nonfinite bit patterns; reserved ranges are always checked, even for
  inactive groups. A set bit denotes a complete present group; explicit zero
  values are meaningful, not absence. Unknown flag/mask bits are rejected, not
  skipped. Unsupported versions and mismatched magic/lengths are rejected.
- `decode` validates into a temporary value before publishing anything. On
  success it always replaces the camera and merges only present groups. Absent
  groups preserve all destination values. `Snapshot.flags`/`mask` are cumulative
  presence metadata: present bits are ORed; absent bits preserve prior metadata.
  They are not a replacement for checking the current wire flags/mask. On any
  failure the destination is byte-for-byte unchanged, including metadata. The
  reader uses byte loads and accepts unaligned source buffers.
- Error precedence: `ERR_ARGUMENT=-6` (nil source/destination), `ERR_LENGTH=-1`
  (short header or wrong actual length), `ERR_VERSION=-2` (unsupported version or
  wrong magic), `ERR_LENGTH=-1` (declared length mismatch), `ERR_FLAGS=-3`
  (unknown bits or v1 nonzero mask), `ERR_RESERVED=-4` (nonzero reserved byte),
  `ERR_FIELD=-5` (invalid active field). The reader does not partially commit.

## Conformance

`examples/scene_snapshot/fixture.py` is an independent Python writer and
reference validator. Run `python3 examples/scene_snapshot/fixture.py OUTPUT_DIR`
to write the named `.bin` records, seed, packed runtime fixtures, and `names`.
The hard-coded SHA-256 values for `v1_golden.bin` and `v2_golden.bin` are:

- v1 (128 bytes): `6ff0f5c4bc87896075ba8ce5b493f563758074f8f878b4fddee2559eba8326e8`
- v2 (288 bytes): `62730b9a2b05862ecc20a7d6ad8abf11c6707038873189f83d6b87aad55e93ca`

`tests/test_std_scene_lsht.sh` runs the same positive and negative fixtures
through the Python validator and checked Hydro reader on native x86-64 and QEMU
AArch64. It compares all 172 destination bytes, tests unaligned sources and
cumulative merges, and checks rollback when the final active field (sky intensity)
is invalid after earlier valid fields would have changed the destination.
