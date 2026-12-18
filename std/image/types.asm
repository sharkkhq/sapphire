// std/image/types.asm — Layer 0: Prefix-Free Cross-Platform Image Types, Enums & Vtables
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).
// All structs use explicit C layout, explicit padding, zero-default ergonomics, and static assertions.

module_version 1, 0, 0

// ============================================================================
// Status / Error Codes (0 = OK, negative = failure)
// ============================================================================
enum Status
	OK = 0
	INVALID = -1
	CORRUPT = -2
	UNSUPPORTED = -3
	BUFFER = -4
	OVERFLOW = -5
	EOF = -6
	NOT_FOUND = -7
	BOMB = -8
end

OK              = 0
ERR_INVALID     = -1
ERR_CORRUPT     = -2
ERR_UNSUPPORTED = -3
ERR_BUFFER      = -4
ERR_OVERFLOW    = -5
ERR_EOF         = -6
ERR_NOT_FOUND   = -7
ERR_BOMB        = -8

// ============================================================================
// Codec Identifiers (>= CUSTOM usable by caller-registered codecs)
// ============================================================================
enum CodecId
	UNKNOWN = 0
	PNG = 1
	JPEG = 2
	QOI = 3
	BMP = 4
	GIF = 5
	WEBP = 6
	TGA = 7
	PNM = 8
	PAM = 9
	PFM = 10
	ICO = 11
	CUR = 12
	TIFF = 13
	DDS = 14
	KTX = 15
	KTX2 = 16
	HDR = 17
	EXR = 18
	FARBFELD = 19
	PCX = 20
	SGI = 21
	ASTC = 22
	PVR = 23
	PKM = 24
	PSD = 25
	FITS = 26
	JPEGLS = 27
	JP2 = 28
	AVIF = 29
	JXL = 30
	XBM = 31
	XPM = 32
	DNG = 33
	SVG = 34
	TEX1 = 35
	CUSTOM = 64
end

CODEC_UNKNOWN  = 0 // advise:ignore enum-opportunity
CODEC_PNG      = 1
CODEC_JPEG     = 2
CODEC_QOI      = 3
CODEC_BMP      = 4
CODEC_GIF      = 5
CODEC_WEBP     = 6
CODEC_TGA      = 7
CODEC_PNM      = 8
CODEC_PAM      = 9
CODEC_PFM      = 10
CODEC_ICO      = 11
CODEC_CUR      = 12
CODEC_TIFF     = 13
CODEC_DDS      = 14
CODEC_KTX      = 15
CODEC_KTX2     = 16
CODEC_HDR      = 17
CODEC_EXR      = 18
CODEC_FARBFELD = 19
CODEC_PCX      = 20
CODEC_SGI      = 21
CODEC_ASTC     = 22
CODEC_PVR      = 23
CODEC_PKM      = 24
CODEC_PSD      = 25
CODEC_FITS     = 26
CODEC_JPEGLS   = 27
CODEC_JP2      = 28
CODEC_AVIF     = 29
CODEC_JXL      = 30
CODEC_XBM      = 31
CODEC_XPM      = 32
CODEC_DNG      = 33
CODEC_SVG      = 34
CODEC_TEX1     = 35
CODEC_CUSTOM   = 64

// ============================================================================
// Pixel Formats (Uncompressed Raster + GPU Block-Compressed)
// ============================================================================
enum PixelFormat
	UNKNOWN = 0
	RGBA8 = 1
	RGB8 = 2
	BGRA8 = 3
	BGR8 = 4
	GRAY8 = 5
	GRAYA8 = 6
	RGBA16 = 7
	RGB16 = 8
	GRAY16 = 9
	GRAYA16 = 10
	RGBA16F = 11
	RGB16F = 12
	RGBA32F = 13
	RGB32F = 14
	GRAY32F = 15
	BC1 = 32
	BC2 = 33
	BC3 = 34
	BC4 = 35
	BC5 = 36
	BC6H_UF16 = 37
	BC6H_SF16 = 38
	BC7 = 39
	ETC1 = 40
	ETC2_RGB = 41
	ETC2_RGBA1 = 42
	ETC2_RGBA8 = 43
	EAC_R11 = 44
	EAC_RG11 = 45
	ASTC_4X4 = 46 // advise:ignore enum-opportunity
	ASTC_5X4 = 47
	ASTC_5X5 = 48
	ASTC_6X5 = 49
	ASTC_6X6 = 50
	ASTC_8X5 = 51
	ASTC_8X6 = 52
	ASTC_8X8 = 53
	ASTC_10X5 = 54
	ASTC_10X6 = 55
	ASTC_10X8 = 56
	ASTC_10X10 = 57
	ASTC_12X10 = 58
	ASTC_12X12 = 59
end

FMT_UNKNOWN    = 0 // advise:ignore enum-opportunity
FMT_RGBA8      = 1
FMT_RGB8       = 2
FMT_BGRA8      = 3
FMT_BGR8       = 4
FMT_GRAY8      = 5
FMT_GRAYA8     = 6
FMT_RGBA16     = 7
FMT_RGB16      = 8
FMT_GRAY16     = 9
FMT_GRAYA16    = 10
FMT_RGBA16F    = 11
FMT_RGB16F     = 12
FMT_RGBA32F    = 13
FMT_RGB32F     = 14
FMT_GRAY32F    = 15
FMT_BC1        = 32 // advise:ignore enum-opportunity
FMT_BC2        = 33
FMT_BC3        = 34
FMT_BC4        = 35
FMT_BC5        = 36
FMT_BC6H_UF16  = 37
FMT_BC6H_SF16  = 38
FMT_BC7        = 39
FMT_ETC1       = 40
FMT_ETC2_RGB   = 41
FMT_ETC2_RGBA1 = 42
FMT_ETC2_RGBA8 = 43
FMT_EAC_R11    = 44
FMT_EAC_RG11   = 45
FMT_ASTC_4X4   = 46
FMT_ASTC_5X4   = 47
FMT_ASTC_5X5   = 48
FMT_ASTC_6X5   = 49
FMT_ASTC_6X6   = 50
FMT_ASTC_8X5   = 51
FMT_ASTC_8X6   = 52
FMT_ASTC_8X8   = 53
FMT_ASTC_10X5  = 54
FMT_ASTC_10X6  = 55
FMT_ASTC_10X8  = 56
FMT_ASTC_10X10 = 57
FMT_ASTC_12X10 = 58
FMT_ASTC_12X12 = 59

// ============================================================================
// Color Space, Transfer Function, Orientation & Animation Enums
// ============================================================================
enum ColorSpace
	SRGB = 0
	LINEAR = 1
	DISPLAY_P3 = 2
	BT2020 = 3
	GRAY = 4
	CMYK = 5
	XYZ = 6
end

CS_SRGB       = 0 // advise:ignore enum-opportunity
CS_LINEAR     = 1
CS_DISPLAY_P3 = 2
CS_BT2020     = 3
CS_GRAY       = 4
CS_CMYK       = 5
CS_XYZ        = 6

enum Transfer
	SRGB = 0
	LINEAR = 1
	PQ = 2
	HLG = 3
	GAMMA22 = 4
end

TRANSFER_SRGB    = 0 // advise:ignore enum-opportunity
TRANSFER_LINEAR  = 1
TRANSFER_PQ      = 2
TRANSFER_HLG     = 3
TRANSFER_GAMMA22 = 4

// EXIF Orientation values (CIPA DC-008: 1..8, 0 = unspecified/normal)
enum Orientation
	NORMAL = 1
	FLIP_H = 2
	ROT_180 = 3
	FLIP_V = 4
	TRANSPOSE = 5
	ROT_90_CW = 6
	TRANSVERSE = 7
	ROT_270_CW = 8
end

ORIENT_NORMAL     = 1 // advise:ignore enum-opportunity
ORIENT_FLIP_H     = 2
ORIENT_ROT_180    = 3
ORIENT_FLIP_V     = 4
ORIENT_TRANSPOSE  = 5
ORIENT_ROT_90_CW  = 6
ORIENT_TRANSVERSE = 7
ORIENT_ROT_270_CW = 8

// Animation disposal & blending (matches APNG / GIF / WebP)
enum DisposeOp
	NONE = 0
	BACKGROUND = 1
	PREVIOUS = 2
end

DISPOSE_NONE       = 0
DISPOSE_BACKGROUND = 1
DISPOSE_PREVIOUS   = 2

enum BlendOp
	SOURCE = 0
	OVER = 1
end

BLEND_SOURCE = 0
BLEND_OVER   = 1

// ImageInfo.flags bitmask
IMG_FLAG_HAS_ALPHA    = 1
IMG_FLAG_PREMUL_ALPHA = 2
IMG_FLAG_ANIMATED     = 4
IMG_FLAG_HDR          = 8
IMG_FLAG_INTERLACED   = 16
IMG_FLAG_CUBEMAP      = 32
IMG_FLAG_VOLUME_3D    = 64
IMG_FLAG_HAS_CICP     = 128

// DecodeDesc.flags bitmask
DEC_FLAG_APPLY_ORIENT = 1
DEC_FLAG_KEEP_BLOCKS  = 2
DEC_FLAG_PREMUL_ALPHA = 4

// EncodeDesc.flags bitmask
ENC_FLAG_LOSSLESS     = 1
ENC_FLAG_RLE          = 2
ENC_FLAG_TOP_DOWN     = 4
ENC_FLAG_FAST         = 8
ENC_FLAG_ALPHA        = 16

// ============================================================================
// Core Image Metadata & Codec Dispatch Structs (layout=c)
// ============================================================================

struct ScratchSlice, layout=c
	data:   u64 // hydro: *u8
	length: u64 // hydro: usize
end
assert ScratchSlice.SIZE == 16
assert ScratchSlice.ALIGN == 8
assert ScratchSlice.data == 0
assert ScratchSlice.length == 8

struct ImageInfo, layout=c
	width:           u32
	height:          u32
	depth_or_layers: u32
	mip_count:       u32
	frame_count:     u32
	loop_count:      u32
	codec:           u32
	pixel_format:    u32
	color_space:     u16
	transfer:        u16
	bit_depth:       u8
	channels:        u8
	orientation:     u8
	flags:           u8
	cicp:            u8[4] // hydro: [4]u8
	hotspot_x:       u16
	hotspot_y:       u16
	scratch_needed:  u64
	decoded_bytes:   u64
end
assert ImageInfo.SIZE == 64
assert ImageInfo.ALIGN == 8
assert ImageInfo.width == 0
assert ImageInfo.height == 4
assert ImageInfo.depth_or_layers == 8
assert ImageInfo.mip_count == 12
assert ImageInfo.frame_count == 16
assert ImageInfo.loop_count == 20
assert ImageInfo.codec == 24
assert ImageInfo.pixel_format == 28
assert ImageInfo.color_space == 32
assert ImageInfo.transfer == 34
assert ImageInfo.bit_depth == 36
assert ImageInfo.channels == 37
assert ImageInfo.orientation == 38
assert ImageInfo.flags == 39
assert ImageInfo.cicp == 40
assert ImageInfo.hotspot_x == 44
assert ImageInfo.hotspot_y == 46
assert ImageInfo.scratch_needed == 48
assert ImageInfo.decoded_bytes == 56

struct FrameInfo, layout=c
	x:          u32
	y:          u32
	width:      u32
	height:     u32
	delay_ms:   u32
	index:      u32
	bg_rgba:    u32 // little-endian packed RGBA8: R | (G<<8) | (B<<16) | (A<<24)
	dispose_op: u8
	blend_op:   u8
	flags:      u16
end
assert FrameInfo.SIZE == 32
assert FrameInfo.ALIGN == 4
assert FrameInfo.x == 0
assert FrameInfo.y == 4
assert FrameInfo.width == 8
assert FrameInfo.height == 12
assert FrameInfo.delay_ms == 16
assert FrameInfo.index == 20
assert FrameInfo.bg_rgba == 24
assert FrameInfo.dispose_op == 28
assert FrameInfo.blend_op == 29
assert FrameInfo.flags == 30

struct DecodeDesc, layout=c
	src:            u64 // hydro: *const u8
	src_len:        u64 // hydro: usize
	dst:            u64 // hydro: *u8
	dst_capacity:   u64 // hydro: usize
	scratch_ptr:    u64 // hydro: *u8
	scratch_len:    u64 // hydro: usize
	info_out:       u64 // hydro: *ImageInfo
	frame_out:      u64 // hydro: *FrameInfo
	frame_index:    u32
	desired_format: u32
	mip_level:      u32
	flags:          u32
end
assert DecodeDesc.SIZE == 80
assert DecodeDesc.ALIGN == 8
assert DecodeDesc.src == 0
assert DecodeDesc.src_len == 8
assert DecodeDesc.dst == 16
assert DecodeDesc.dst_capacity == 24
assert DecodeDesc.scratch_ptr == 32
assert DecodeDesc.scratch_len == 40
assert DecodeDesc.info_out == 48
assert DecodeDesc.frame_out == 56
assert DecodeDesc.frame_index == 64
assert DecodeDesc.desired_format == 68
assert DecodeDesc.mip_level == 72
assert DecodeDesc.flags == 76

struct EncodeDesc, layout=c
	src:          u64 // hydro: *const u8
	dst:          u64 // hydro: *u8
	dst_capacity: u64 // hydro: usize
	scratch_ptr:  u64 // hydro: *u8
	scratch_len:  u64 // hydro: usize
	out_bytes:    u64 // hydro: *usize
	width:        u32
	height:       u32
	stride_bytes: u32
	src_format:   u32
	quality:      u32
	flags:        u32
	color_space:  u16
	transfer:     u16
	hotspot_x:    u16
	hotspot_y:    u16
end
assert EncodeDesc.SIZE == 80
assert EncodeDesc.ALIGN == 8
assert EncodeDesc.src == 0
assert EncodeDesc.dst == 8
assert EncodeDesc.dst_capacity == 16
assert EncodeDesc.scratch_ptr == 24
assert EncodeDesc.scratch_len == 32
assert EncodeDesc.out_bytes == 40
assert EncodeDesc.width == 48
assert EncodeDesc.height == 52
assert EncodeDesc.stride_bytes == 56
assert EncodeDesc.src_format == 60
assert EncodeDesc.quality == 64
assert EncodeDesc.flags == 68
assert EncodeDesc.color_space == 72
assert EncodeDesc.transfer == 74
assert EncodeDesc.hotspot_x == 76
assert EncodeDesc.hotspot_y == 78

struct DecoderOps, layout=c
	codec_id:      u32
	flags:         u32
	probe:         u64 // hydro: function(*const u8, usize): bool
	decode_header: u64 // hydro: function(*const u8, usize, *ImageInfo): i32
	decode:        u64 // hydro: function(*const DecodeDesc): i32
	reserved:      u64
end
assert DecoderOps.SIZE == 40
assert DecoderOps.ALIGN == 8
assert DecoderOps.codec_id == 0
assert DecoderOps.flags == 4
assert DecoderOps.probe == 8
assert DecoderOps.decode_header == 16
assert DecoderOps.decode == 24
assert DecoderOps.reserved == 32

struct EncoderOps, layout=c
	codec_id:     u32
	flags:        u32
	encode_bound: u64 // hydro: function(u32, u32, u32): usize
	encode:       u64 // hydro: function(*const EncodeDesc): i32
	reserved:     u64
end
assert EncoderOps.SIZE == 32
assert EncoderOps.ALIGN == 8
assert EncoderOps.codec_id == 0
assert EncoderOps.flags == 4
assert EncoderOps.encode_bound == 8
assert EncoderOps.encode == 16
assert EncoderOps.reserved == 24

struct CodecRegistry, layout=c
	slots:    u64 // hydro: *u64
	count:    u32
	capacity: u32
end
assert CodecRegistry.SIZE == 16
assert CodecRegistry.ALIGN == 8
assert CodecRegistry.slots == 0
assert CodecRegistry.count == 8
assert CodecRegistry.capacity == 12
