// std/abi/ruby_audio.asm — Layer 0: Ruby OS AUD1 Audio Service Wire Protocol & Shared Ring ABI
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).
// Exact frozen layout matching Ruby OS user/lib/audio_messages.asm.

module_version 1, 0, 0

// ============================================================================
// Pre-Wired Handle Slots for audio.exe
// ============================================================================

H_AUD_SELF_PROC = (1 << 16) | 0
H_AUD_SELF_SPACE = (1 << 16) | 1
H_AUD_SELF_JOB = (1 << 16) | 2
H_AUD_PCI = (1 << 16) | 3
H_AUD_CTL = (1 << 16) | 4
H_AUD_LOG = (1 << 16) | 5

// ============================================================================
// AUD1 Protocol Magic, Version, Opcodes & Flags
// ============================================================================

AUD_MAGIC = 0x31445541         // "AUD1" LE
AUD_RING_MAGIC = 0x52445541    // "AUDR" LE
AUD_PROTO_VERSION = 1

AUD_OP_GET_STATE = 1 // advise:ignore enum-opportunity
AUD_OP_SET_VOLUME = 2
AUD_OP_OPEN_STREAM = 3
AUD_OP_CLOSE_STREAM = 4
AUD_OP_KICK = 5
AUD_OP_OPEN_CLIENT = 6

// Hardware backend kinds
AUD_BACKEND_NONE = 0
AUD_BACKEND_VIRTIO = 1
AUD_BACKEND_HDA = 2

// Per-client privilege flags
CLIENT_FLAG_VOLUME_ONLY = 1 << 0
CLIENT_FLAG_STREAM = 1 << 1
CLIENT_FLAG_BROKER = 1 << 2

// ============================================================================
// Stream Limits & Lock-Free 64 KiB Shared PCM Ring Geometry
// ============================================================================

MAX_AUD_STREAMS = 8
MAX_AUD_CLIENTS = 16

AUD_SAMPLE_RATE = 48000
AUD_CHANNELS = 2
AUD_BYTES_PER_FRAME = 4

AUD_RING_VMO_BYTES = 65536
AUD_RING_HEADER_BYTES = 64
AUD_RING_CAP_FRAMES = 16368
AUD_PERIOD_FRAMES = 1024
AUD_PERIOD_BYTES = 4096

assert (AUD_RING_HEADER_BYTES + (AUD_RING_CAP_FRAMES * AUD_BYTES_PER_FRAME)) == AUD_RING_VMO_BYTES

// ============================================================================
// Frozen Wire Structs (layout=c, Compile-Time Size & Offset Proofs)
// ============================================================================

// Client -> audio.exe Request (32 bytes)
struct AudReq, layout=c
	magic: u32
	version: u16
	op: u16
	seq: u64
	arg0: u32
	arg1: u32
	arg2: u32
	arg3: u32
end

assert AudReq.SIZE == 32
assert AudReq.ALIGN == 8
assert AudReq.magic == 0x00
assert AudReq.version == 0x04
assert AudReq.op == 0x06
assert AudReq.seq == 0x08
assert AudReq.arg0 == 0x10
assert AudReq.arg1 == 0x14
assert AudReq.arg2 == 0x18
assert AudReq.arg3 == 0x1C

// audio.exe -> Client Generic / Unified Response (48 bytes)
struct AudResp, layout=c
	magic: u32
	status: i32
	seq: u64
	volume_pct: u32
	muted: u32
	active_streams: u32
	backend_kind: u32
	sample_rate: u32
	channels: u32
	stream_id: u32
	ring_cap_frames: u32
end

assert AudResp.SIZE == 48
assert AudResp.ALIGN == 8
assert AudResp.magic == 0x00
assert AudResp.status == 0x04
assert AudResp.seq == 0x08
assert AudResp.volume_pct == 0x10
assert AudResp.muted == 0x14
assert AudResp.active_streams == 0x18
assert AudResp.backend_kind == 0x1C
assert AudResp.sample_rate == 0x20
assert AudResp.channels == 0x24
assert AudResp.stream_id == 0x28
assert AudResp.ring_cap_frames == 0x2C

// Typed State Response View (48 bytes, exact AudResp layout)
struct AudStateResp, layout=c
	magic: u32
	status: i32
	seq: u64
	volume_pct: u32
	muted: u32
	active_streams: u32
	backend_kind: u32
	sample_rate: u32
	channels: u32
	reserved0: u32
	reserved1: u32
end

assert AudStateResp.SIZE == 48
assert AudStateResp.ALIGN == 8

// Typed Open-Stream Response View (48 bytes, exact AudResp layout)
struct AudOpenResp, layout=c
	magic: u32
	status: i32
	seq: u64
	volume_pct: u32
	muted: u32
	active_streams: u32
	backend_kind: u32
	sample_rate: u32
	channels: u32
	stream_id: u32
	ring_cap_frames: u32
end

assert AudOpenResp.SIZE == 48
assert AudOpenResp.ALIGN == 8

// Lock-Free 64 KiB Shared PCM Ring Header (64 bytes at VmObj +0x00)
// Frames begin at +0x40: S16_LE stereo [left: i16, right: i16] * 16368 frames = 65472 bytes.
struct AudRingHeader, layout=c
	magic: u32
	version: u32
	cap_frames: u32
	sample_rate: u32
	channels: u32
	flags: u32
	write_idx: u32
	read_idx: u32
	underruns: u32
	reserved: u8[28]
end

assert AudRingHeader.SIZE == 64
assert AudRingHeader.ALIGN == 4
assert AudRingHeader.magic == 0x00
assert AudRingHeader.version == 0x04
assert AudRingHeader.cap_frames == 0x08
assert AudRingHeader.sample_rate == 0x0C
assert AudRingHeader.channels == 0x10
assert AudRingHeader.flags == 0x14
assert AudRingHeader.write_idx == 0x18
assert AudRingHeader.read_idx == 0x1C
assert AudRingHeader.underruns == 0x20
