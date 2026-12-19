// std/audio/types.asm — Layer 0: Prefix-Free Cross-Platform Audio Types, Enums & Vtables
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
	NEED_MORE = -5
	OVERFLOW = -6
	SEEK = -7
	IO = -8
	EOF = -9
	BUSY = -10
end

// ============================================================================
// Sample Formats
// ============================================================================
enum SampleFormat
	UNKNOWN = 0
	U8 = 1
	I16 = 2
	I24 = 3
	I32 = 4
	F32 = 5
	F64 = 6
	I16_BE = 7
	I24_BE = 8
	I32_BE = 9
	F32_BE = 10
	F64_BE = 11
	MULAW = 12
	ALAW = 13
end

// ============================================================================
// Codec & Container Identifiers (>= CUSTOM usable by caller-registered codecs)
// ============================================================================
enum CodecId
	UNKNOWN = 0
	PCM = 1
	WAV = 2
	AIFF = 3
	AU = 4
	FLAC = 5
	QOA = 6
	IMA_ADPCM = 7
	MS_ADPCM = 8
	MP3 = 9
	OGG_VORBIS = 10
	OGG_OPUS = 11
	OGG_FLAC = 12
	RAW_OPUS = 13
	CUSTOM = 16
end

// ============================================================================
// Seeking, Stream Metadata & Channel Speaker Masks
// ============================================================================
enum SeekWhence
	SET = 0
	CUR = 1
	END = 2
end

enum StreamFlags
	SEEKABLE = 1
	LOSSLESS = 2
	VBR = 4
	LIVE = 8
	HAS_LOOP = 16
	BIG_ENDIAN = 32
end

enum ChannelMask
	FL = 0x0001
	FR = 0x0002
	FC = 0x0004
	LFE = 0x0008
	BL = 0x0010
	BR = 0x0020
	FLC = 0x0040
	FRC = 0x0080
	BC = 0x0100
	SL = 0x0200
	SR = 0x0400
	TC = 0x0800
	TFL = 0x1000
	TFC = 0x2000
	TFR = 0x4000
	TBL = 0x8000
	TBC = 0x10000
	TBR = 0x20000
	MONO = 0x0004
	STEREO = 0x0003
	QUAD = 0x0033
	SURROUND_5_1 = 0x003F
	SURROUND_7_1 = 0x063F
	ATMOS_5_1_2 = 0x503F
	ATMOS_5_1_4 = 0x2D03F
	ATMOS_7_1_4 = 0x2D63F
end

// ============================================================================
// Resampling, DSP & Mixer Enums (0 = sensible default)
// ============================================================================
enum ResampleQuality
	FAST = 0
	MEDIUM = 1
	HIGH = 2
end

enum FilterKind
	LOWPASS = 0
	HIGHPASS = 1
	BANDPASS = 2
	NOTCH = 3
	ALLPASS = 4
	PEAKING = 5
	LOW_SHELF = 6
	HIGH_SHELF = 7
end

enum PanLaw
	EQUAL_POWER = 0
	LINEAR = 1
	CONSTANT_SUM = 2
end

enum AttenuationModel
	NONE = 0
	INVERSE = 1
	LINEAR = 2
	EXPONENTIAL = 3
end

enum WaveKind
	SINE = 0
	TRIANGLE = 1
	SAW = 2
	SQUARE = 3
	WHITE_NOISE = 4
	PINK_NOISE = 5
end

enum VoiceSourceKind
	NONE = 0
	PCM = 1
	DECODER = 2
	CALLBACK = 3
end

enum VoiceFlags
	ACTIVE = 1
	PAUSED = 2
	LOOPING = 4
	FADE_STOP = 8
	MUTED = 16
	SPATIAL = 32
end

enum BusFlags
	ACTIVE = 1
	MUTED = 2
	SOLO = 4
	BYPASS_FX = 8
end

enum AdsrStage
	IDLE = 0
	ATTACK = 1
	DECAY = 2
	SUSTAIN = 3
	RELEASE = 4
end

// ============================================================================
// Core Format & Buffer Descriptors
// ============================================================================

struct AudioFormat, layout=c
	sample_rate:  u32
	channels:     u32
	format:       u32
	channel_mask: u32
	frame_bytes:  u32
	_pad:         u32
end

assert AudioFormat.SIZE == 24
assert AudioFormat.ALIGN == 4
assert AudioFormat.sample_rate == 0
assert AudioFormat.channels == 4
assert AudioFormat.format == 8
assert AudioFormat.channel_mask == 12
assert AudioFormat.frame_bytes == 16

struct StreamInfo, layout=c
	format:       AudioFormat
	codec:        u32
	flags:        u32
	total_frames: u64
	loop_start:   u64
	loop_end:     u64
	bitrate_bps:  u32
	pre_skip:     u32
end

assert StreamInfo.SIZE == 64
assert StreamInfo.ALIGN == 8
assert StreamInfo.format == 0
assert StreamInfo.codec == 24
assert StreamInfo.flags == 28
assert StreamInfo.total_frames == 32
assert StreamInfo.loop_start == 40
assert StreamInfo.loop_end == 48
assert StreamInfo.bitrate_bps == 56
assert StreamInfo.pre_skip == 60

struct ScratchSlice, layout=c
	buf: ptr
	len: usize
end

assert ScratchSlice.SIZE == 16
assert ScratchSlice.ALIGN == 8
assert ScratchSlice.buf == 0
assert ScratchSlice.len == 8

struct AudioBuffer, layout=c
	data:         ptr
	frames:       u32
	cap_frames:   u32
	channels:     u32
	format:       u32
	sample_rate:  u32
	stride_bytes: u32
end

assert AudioBuffer.SIZE == 32
assert AudioBuffer.ALIGN == 8
assert AudioBuffer.data == 0
assert AudioBuffer.frames == 8
assert AudioBuffer.cap_frames == 12
assert AudioBuffer.channels == 16
assert AudioBuffer.format == 20
assert AudioBuffer.sample_rate == 24
assert AudioBuffer.stride_bytes == 28

// ============================================================================
// Streaming ByteSource / ByteSink Vtables & Freestanding Adapters
// ============================================================================

struct ByteSource, layout=c
	read: ptr
	seek: ptr
	tell: ptr
	size: ptr
	ctx:  ptr
end

assert ByteSource.SIZE == 40
assert ByteSource.ALIGN == 8
assert ByteSource.read == 0
assert ByteSource.seek == 8
assert ByteSource.tell == 16
assert ByteSource.size == 24
assert ByteSource.ctx == 32

struct ByteSink, layout=c
	write: ptr
	seek:  ptr
	tell:  ptr
	flush: ptr
	ctx:   ptr
end

assert ByteSink.SIZE == 40
assert ByteSink.ALIGN == 8
assert ByteSink.write == 0
assert ByteSink.seek == 8
assert ByteSink.tell == 16
assert ByteSink.flush == 24
assert ByteSink.ctx == 32

struct MemSource, layout=c
	data: ptr
	len:  usize
	pos:  usize
	_pad: u64
end

assert MemSource.SIZE == 32
assert MemSource.ALIGN == 8
assert MemSource.data == 0
assert MemSource.len == 8
assert MemSource.pos == 16

struct MemSink, layout=c
	data:    ptr
	cap:     usize
	pos:     usize
	written: usize
end

assert MemSink.SIZE == 32
assert MemSink.ALIGN == 8
assert MemSink.data == 0
assert MemSink.cap == 8
assert MemSink.pos == 16
assert MemSink.written == 24

struct ByteRing, layout=c
	buf:        ptr
	cap:        usize
	read_pos:   usize
	write_pos:  usize
	count:      usize
	total_read: u64
	eof:        u32
	_pad:       u32
end

assert ByteRing.SIZE == 56
assert ByteRing.ALIGN == 8
assert ByteRing.buf == 0
assert ByteRing.cap == 8
assert ByteRing.read_pos == 16
assert ByteRing.write_pos == 24
assert ByteRing.count == 32
assert ByteRing.total_read == 40
assert ByteRing.eof == 48

// Lock-free SPSC frame-oriented PCM ring (3 x 64-byte cache lines)
struct PcmRing, layout=c
	read_idx:    u64
	underruns:   u64
	_pad0:       u8[48]
	write_idx:   u64
	overruns:    u64
	_pad1:       u8[48]
	buf:         ptr
	cap_frames:  u64
	mask:        u64
	frame_bytes: u32
	channels:    u32
	sample_rate: u32
	format:      u32
	_pad2:       u8[24]
end

assert PcmRing.SIZE == 192
assert PcmRing.ALIGN == 8
assert PcmRing.read_idx == 0
assert PcmRing.underruns == 8
assert PcmRing.write_idx == 64
assert PcmRing.overruns == 72
assert PcmRing.buf == 128
assert PcmRing.cap_frames == 136
assert PcmRing.mask == 144
assert PcmRing.frame_bytes == 152
assert PcmRing.channels == 156
assert PcmRing.sample_rate == 160
assert PcmRing.format == 164

struct RingSpan, layout=c
	ptr0:    ptr
	ptr1:    ptr
	frames0: u32
	frames1: u32
end

assert RingSpan.SIZE == 24
assert RingSpan.ALIGN == 8
assert RingSpan.ptr0 == 0
assert RingSpan.ptr1 == 8
assert RingSpan.frames0 == 16
assert RingSpan.frames1 == 20

// ============================================================================
// Unified Codec Vtables & Registry
// ============================================================================

struct DecoderOps, layout=c
	codec_id:      u32
	_pad:          u32
	probe:         ptr
	query_scratch: ptr
	open:          ptr
	read_f32:      ptr
	read_i16:      ptr
	seek:          ptr
	reset:         ptr
end

assert DecoderOps.SIZE == 64
assert DecoderOps.ALIGN == 8
assert DecoderOps.codec_id == 0
assert DecoderOps.probe == 8
assert DecoderOps.query_scratch == 16
assert DecoderOps.open == 24
assert DecoderOps.read_f32 == 32
assert DecoderOps.read_i16 == 40
assert DecoderOps.seek == 48
assert DecoderOps.reset == 56

struct AudioDecoder, layout=c
	ops:   ptr
	state: ptr
	src:   ptr
	info:  StreamInfo
	flags: u32
	_pad:  u32
end

assert AudioDecoder.SIZE == 96
assert AudioDecoder.ALIGN == 8
assert AudioDecoder.ops == 0
assert AudioDecoder.state == 8
assert AudioDecoder.src == 16
assert AudioDecoder.info == 24
assert AudioDecoder.flags == 88

struct EncoderConfig, layout=c
	format:      AudioFormat
	codec:       u32
	quality:     u32
	bitrate_bps: u32
	flags:       u32
end

assert EncoderConfig.SIZE == 40
assert EncoderConfig.ALIGN == 4
assert EncoderConfig.format == 0
assert EncoderConfig.codec == 24
assert EncoderConfig.quality == 28
assert EncoderConfig.bitrate_bps == 32
assert EncoderConfig.flags == 36

struct EncoderOps, layout=c
	codec_id:      u32
	_pad:          u32
	query_scratch: ptr
	open:          ptr
	write_f32:     ptr
	write_i16:     ptr
	finish:        ptr
end

assert EncoderOps.SIZE == 48
assert EncoderOps.ALIGN == 8
assert EncoderOps.codec_id == 0
assert EncoderOps.query_scratch == 8
assert EncoderOps.open == 16
assert EncoderOps.write_f32 == 24
assert EncoderOps.write_i16 == 32
assert EncoderOps.finish == 40

struct AudioEncoder, layout=c
	ops:   ptr
	state: ptr
	sink:  ptr
	cfg:   EncoderConfig
end

assert AudioEncoder.SIZE == 64
assert AudioEncoder.ALIGN == 8
assert AudioEncoder.ops == 0
assert AudioEncoder.state == 8
assert AudioEncoder.sink == 16
assert AudioEncoder.cfg == 24

struct CodecRegistry, layout=c
	decoders:  ptr
	dec_count: u32
	dec_cap:   u32
	encoders:  ptr
	enc_count: u32
	enc_cap:   u32
end

assert CodecRegistry.SIZE == 32
assert CodecRegistry.ALIGN == 8
assert CodecRegistry.decoders == 0
assert CodecRegistry.dec_count == 8
assert CodecRegistry.dec_cap == 12
assert CodecRegistry.encoders == 16
assert CodecRegistry.enc_count == 24
assert CodecRegistry.enc_cap == 28

// ============================================================================
// PCM Conversion, Channel Matrix & Metering Descriptors
// ============================================================================

struct ConvertDesc, layout=c
	src:       ptr
	dst:       ptr
	samples:   usize
	src_fmt:   u32
	dst_fmt:   u32
	dither:    u32
	_pad:      u32
	rng_state: ptr
end

assert ConvertDesc.SIZE == 48
assert ConvertDesc.ALIGN == 8
assert ConvertDesc.src == 0
assert ConvertDesc.dst == 8
assert ConvertDesc.samples == 16
assert ConvertDesc.src_fmt == 24
assert ConvertDesc.dst_fmt == 28
assert ConvertDesc.dither == 32
assert ConvertDesc.rng_state == 40

struct MatrixDesc, layout=c
	src:    ptr
	dst:    ptr
	matrix: ptr
	frames: u32
	in_ch:  u32
	out_ch: u32
	_pad:   u32
end

assert MatrixDesc.SIZE == 40
assert MatrixDesc.ALIGN == 8
assert MatrixDesc.src == 0
assert MatrixDesc.dst == 8
assert MatrixDesc.matrix == 16
assert MatrixDesc.frames == 24
assert MatrixDesc.in_ch == 28
assert MatrixDesc.out_ch == 32

struct MeterResult, layout=c
	peak_f32:        u32
	rms_f32:         u32
	clipped_samples: u32
	_pad:            u32
end

assert MeterResult.SIZE == 16
assert MeterResult.ALIGN == 4
assert MeterResult.peak_f32 == 0
assert MeterResult.rms_f32 == 4
assert MeterResult.clipped_samples == 8

// ============================================================================
// Resampler, DSP & Mixer Structs (Caller-Owned, Zero Artificial Caps)
// ============================================================================

struct Resampler, layout=c
	history:     ptr
	history_cap: usize
	phase_q32:   u64
	step_q32:    u64
	src_rate:    u32
	dst_rate:    u32
	channels:    u32
	quality:     u32
	taps:        u32
	hist_len:    u32
	cutoff_f32:  u32
	_pad:        u32
end

assert Resampler.SIZE == 64
assert Resampler.ALIGN == 8
assert Resampler.history == 0
assert Resampler.history_cap == 8
assert Resampler.phase_q32 == 16
assert Resampler.step_q32 == 24
assert Resampler.src_rate == 32
assert Resampler.dst_rate == 36
assert Resampler.channels == 40
assert Resampler.quality == 44
assert Resampler.taps == 48
assert Resampler.hist_len == 52
assert Resampler.cutoff_f32 == 56

struct ResampleIO, layout=c
	src:          ptr
	dst:          ptr
	src_frames:   u32
	src_consumed: u32
	dst_cap:      u32
	dst_written:  u32
end

assert ResampleIO.SIZE == 32
assert ResampleIO.ALIGN == 8
assert ResampleIO.src == 0
assert ResampleIO.dst == 8
assert ResampleIO.src_frames == 16
assert ResampleIO.src_consumed == 20
assert ResampleIO.dst_cap == 24
assert ResampleIO.dst_written == 28

struct BiquadCoeffs, layout=c
	b0: u64
	b1: u64
	b2: u64
	a1: u64
	a2: u64
end

assert BiquadCoeffs.SIZE == 40
assert BiquadCoeffs.ALIGN == 8

struct BiquadState, layout=c
	z1: u64
	z2: u64
end

assert BiquadState.SIZE == 16
assert BiquadState.ALIGN == 8

struct BiquadDesign, layout=c
	kind:        u32
	sample_rate: u32
	freq_f32:    u32
	q_f32:       u32
	gain_db_f32: u32
	_pad:        u32
end

assert BiquadDesign.SIZE == 24
assert BiquadDesign.ALIGN == 4

struct Compressor, layout=c
	sample_rate:      u32
	threshold_f32:    u32
	ratio_f32:        u32
	knee_f32:         u32
	attack_coeff_f32: u32
	release_coeff_f32: u32
	makeup_gain_f32:  u32
	env_f32:          u32
	gate_thresh_f32:  u32
	gain_red_f32:     u32
	rms_mode:         u32
	_pad:             u32
	lookahead_buf:    ptr
	lookahead_frames: u32
	lookahead_pos:    u32
end

assert Compressor.SIZE == 64
assert Compressor.ALIGN == 8

struct DelayLine, layout=c
	buf:               ptr
	cap_samples:       u32
	write_pos:         u32
	delay_samples_f32: u32
	feedback_f32:      u32
	damping_f32:       u32
	wet_f32:           u32
	dry_f32:           u32
	lp_state_f32:      u32
end

assert DelayLine.SIZE == 40
assert DelayLine.ALIGN == 8

struct Reverb, layout=c
	mem:         ptr
	mem_bytes:   usize
	sample_rate: u32
	room_f32:    u32
	damp_f32:    u32
	wet_f32:     u32
	dry_f32:     u32
	width_f32:   u32
	initialized: u32
	_pad:        u32
end

assert Reverb.SIZE == 48
assert Reverb.ALIGN == 8

struct Oscillator, layout=c
	phase_f64:   u64
	inc_f64:     u64
	kind:        u32
	sample_rate: u32
	rng_state:   u32
	pink_state:  u32[3]
end

assert Oscillator.SIZE == 40
assert Oscillator.ALIGN == 8

struct Adsr, layout=c
	sample_rate:   u32
	stage:         u32
	level_f32:     u32
	attack_inc:    u32
	decay_inc:     u32
	sustain_level: u32
	release_inc:   u32
	_pad:          u32
end

assert Adsr.SIZE == 32
assert Adsr.ALIGN == 4

struct SpatialParams, layout=c
	src_x:    u32
	src_y:    u32
	src_z:    u32
	lst_x:    u32
	lst_y:    u32
	lst_z:    u32
	fwd_x:    u32
	fwd_y:    u32
	fwd_z:    u32
	ref_dist: u32
	max_dist: u32
	rolloff:  u32
end

assert SpatialParams.SIZE == 48
assert SpatialParams.ALIGN == 4

struct SpatialOut, layout=c
	gain_f32:    u32
	pan_f32:     u32
	doppler_f32: u32
	_pad:        u32
end

assert SpatialOut.SIZE == 16
assert SpatialOut.ALIGN == 4

struct Voice, layout=c
	flags:         u32
	source_kind:   u32
	bus_id:        u32
	aux_bus_id:    u32
	priority:      u32
	generation:    u32
	src_format:    u32
	src_channels:  u32
	src_rate:      u32
	pan_law:       u32
	gain_f32:      u32
	target_gain_f32: u32
	gain_step_f32: u32
	gain_ramp_rem: u32
	pan_f32:       u32
	aux_send_f32:  u32
	pitch_f32:     u32
	loop_rem:      i32
	phase_q32:     u64
	src_ptr:       ptr
	src_ctx:       ptr
	src_frames:    u64
	cursor_frame:  u64
	loop_start:    u64
	loop_end:      u64
	chan_gains:    ptr
	resampler:     ptr
	prev_sample_l: u32
	prev_sample_r: u32
	start_delay:   u32
	_pad:          u32
end

assert Voice.SIZE == 160
assert Voice.ALIGN == 8
assert Voice.flags == 0
assert Voice.source_kind == 4
assert Voice.bus_id == 8
assert Voice.aux_bus_id == 12
assert Voice.phase_q32 == 72
assert Voice.src_ptr == 80
assert Voice.src_ctx == 88
assert Voice.src_frames == 96
assert Voice.cursor_frame == 104
assert Voice.loop_start == 112
assert Voice.loop_end == 120
assert Voice.chan_gains == 128
assert Voice.resampler == 136

struct Bus, layout=c
	flags:           u32
	parent_bus:      u32
	gain_f32:        u32
	target_gain_f32: u32
	gain_step_f32:   u32
	gain_ramp_rem:   u32
	pan_f32:         u32
	peak_f32:        u32
	rms_f32:         u32
	_pad:            u32
	fx_fn:           ptr
	fx_ctx:          ptr
	buf_ptr:         ptr
end

assert Bus.SIZE == 64
assert Bus.ALIGN == 8
assert Bus.flags == 0
assert Bus.parent_bus == 4
assert Bus.gain_f32 == 8
assert Bus.fx_fn == 40
assert Bus.fx_ctx == 48
assert Bus.buf_ptr == 56

struct MixerConfig, layout=c
	sample_rate: u32
	channels:    u32
	voice_cap:   u32
	bus_cap:     u32
	voices:      ptr
	buses:       ptr
	work_buf:    ptr
	work_floats: usize
end

assert MixerConfig.SIZE == 48
assert MixerConfig.ALIGN == 8
assert MixerConfig.sample_rate == 0
assert MixerConfig.channels == 4
assert MixerConfig.voice_cap == 8
assert MixerConfig.bus_cap == 12
assert MixerConfig.voices == 16
assert MixerConfig.buses == 24
assert MixerConfig.work_buf == 32
assert MixerConfig.work_floats == 40

struct Mixer, layout=c
	sample_rate:     u32
	channels:        u32
	voice_cap:       u32
	bus_cap:         u32
	voices:          ptr
	buses:           ptr
	work_buf:        ptr
	work_floats:     usize
	master_gain_f32: u32
	limiter_on:      u32
	dither_on:       u32
	rng_state:       u32
	total_rendered:  u64
end

assert Mixer.SIZE == 72
assert Mixer.ALIGN == 8
assert Mixer.sample_rate == 0
assert Mixer.channels == 4
assert Mixer.voice_cap == 8
assert Mixer.bus_cap == 12
assert Mixer.voices == 16
assert Mixer.buses == 24
assert Mixer.work_buf == 32
assert Mixer.work_floats == 40
assert Mixer.master_gain_f32 == 48
assert Mixer.total_rendered == 64

struct PlayPcmDesc, layout=c
	data:       ptr
	frames:     u64
	sample_rate: u32
	channels:   u32
	format:     u32
	bus_id:     u32
	gain_f32:   u32
	pan_f32:    u32
	pitch_f32:  u32
	loop_count: i32
	loop_start: u64
	loop_end:   u64
	resampler:  ptr
end

assert PlayPcmDesc.SIZE == 72
assert PlayPcmDesc.ALIGN == 8

struct PlayStreamDesc, layout=c
	decoder:    ptr
	resampler:  ptr
	bus_id:     u32
	gain_f32:   u32
	pan_f32:    u32
	pitch_f32:  u32
	loop_count: i32
	_pad:       u32
end

assert PlayStreamDesc.SIZE == 40
assert PlayStreamDesc.ALIGN == 8
