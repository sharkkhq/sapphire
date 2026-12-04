// std/audio/wav.asm — Layer 1: Freestanding RIFF/WAVE Audio Parser, Writer & PCM Mixer
// Dependencies: none (genuinely freestanding, zero OS imports, zero global state)
// Regions: text

if_arch x86
    bits 64
end

WAV_FMT_PCM        = 1
WAV_FMT_IEEE_FLOAT = 3

struct WavInfo, layout=c
    audio_fmt:       u16
    channels:        u16
    bits_per_sample: u16
    _pad:            u16
    sample_rate:     u32
    num_frames:      u32
    data_off:        u64
    data_len:        u64
end
assert WavInfo.SIZE == 32
assert WavInfo.audio_fmt == 0
assert WavInfo.channels == 2
assert WavInfo.bits_per_sample == 4
assert WavInfo._pad == 6
assert WavInfo.sample_rate == 8
assert WavInfo.num_frames == 12
assert WavInfo.data_off == 16
assert WavInfo.data_len == 24

// ---- Public Contracts ----

// hydro: function wav_parse(src: *const u8, src_len: usize, out: *WavInfo): bool
contract wav_parse
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

// hydro: function wav_write_header(dst: *u8, dst_cap: usize, sample_rate: u32, channels: u32, bits_per_sample: u32, num_frames: u32): (usize, bool)
contract wav_write_header
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// hydro: function pcm_mix_i16(dst: *i16, src: *const i16, num_samples: usize, gain_q15: i32)
contract pcm_mix_i16
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ---- Internal Helper Contracts ----

contract _udiv64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

// ---- Code ----
region text, align=16

// _udiv64(num: u64, den: u64) -> quotient: u64 (assumes den != 0)
_udiv64:
    do
        let num @ abi.arg0, den @ abi.arg1
        let quot @ abi.arg2, rem @ abi.arg3, cnt @ abi.arg4
        let bit @ abi.t0, tmp @ abi.t1
        let res @ abi.ret0

        quot = 0
        rem = 0
        cnt = 64
        while cnt ~= 0 do
            rem <<= 1
            bit = num
            bit >>= 63
            rem |= bit
            num <<= 1
            quot <<= 1
            if rem >=u den then
                rem -= den
                quot |= 1
            end
            cnt -= 1
        end
        res := quot
        ret
    end

// wav_parse(src: *const u8, src_len: usize, out: *WavInfo) -> bool
wav_parse:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let s_src @ abi.s0, s_end @ abi.s1, s_out @ abi.s2
        let s_pos @ abi.s3, s_flags @ abi.s4, s_bpf @ abi.s5

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, locals(audio_fmt: u64, channels: u64, bps: u64, srate: u64, doff: u64, dlen: u64, ok: u64), align 16
            s_src = a0
            s_end = a1
            s_out = a2
            t0 = 0
            mem64[stack + frame.ok] = t0
            s_flags = 0
            s_bpf = 0

            // Must have at least 12 bytes ("RIFF" + size + "WAVE")
            if s_end >=u 12 then
                // Check "RIFF" (0x46464952 LE)
                t0 = mem32[s_src]
                movi @t1, 0x46464952
                if t0:32 == t1:32 then
                    // Check "WAVE" (0x45564157 LE) at offset 8
                    t0 = mem32[s_src + 8]
                    movi @t1, 0x45564157
                    if t0:32 == t1:32 then
                        // Validate RIFF size: riff_size >= 4 and 8 + riff_size <= src_len
                        t0 = mem32[s_src + 4]
                        if t0 >=u 4 then
                            t1 = t0
                            t1 += 8
                            if t1 <=u s_end then
                                s_end = t1
                                s_pos = 12
                                a5 = 1          // valid = 1

                                while a5 ~= 0 do
                                    // Need at least 8 bytes for chunk header
                                    t0 = s_end
                                    t0 -= s_pos
                                    if t0 <u 8 then
                                        a5 = 0
                                    else
                                        a3 = s_src
                                        a3 += s_pos
                                        t0 = mem32[a3]          // chunk_id
                                        a4 = mem32[a3 + 4]      // chunk_size
                                        s_pos += 8

                                        // Bounds check chunk payload
                                        t1 = s_end
                                        t1 -= s_pos
                                        if a4 >u t1 then
                                            // Truncated chunk -> fail immediately
                                            s_flags = 0
                                            a5 = 0
                                        else
                                            // Check "fmt " (0x20746d66 LE)
                                            movi @t1, 0x20746d66
                                            if t0:32 == t1:32 then
                                                if a4 <u 16 then
                                                    s_flags = 0
                                                    a5 = 0
                                                else
                                                    a3 = s_src
                                                    a3 += s_pos
                                                    // audio_fmt at +0 (must be 1 or 3)
                                                    t0 = mem16[a3]
                                                    if t0 ~= WAV_FMT_PCM then
                                                        if t0 ~= WAV_FMT_IEEE_FLOAT then
                                                            s_flags = 0
                                                            a5 = 0
                                                        end
                                                    end
                                                    if a5 ~= 0 then
                                                        mem64[stack + frame.audio_fmt] = t0
                                                        // channels at +2 (1..8)
                                                        t0 = mem16[a3 + 2]
                                                        if t0 == 0 then
                                                            s_flags = 0
                                                            a5 = 0
                                                        elseif t0 >u 8 then
                                                            s_flags = 0
                                                            a5 = 0
                                                        else
                                                            mem64[stack + frame.channels] = t0
                                                            // sample_rate at +4 (> 0)
                                                            t1 = mem32[a3 + 4]
                                                            if t1 == 0 then
                                                                s_flags = 0
                                                                a5 = 0
                                                            else
                                                                mem64[stack + frame.srate] = t1
                                                                // bits_per_sample at +14 (8, 16, 24, 32)
                                                                t1 = mem16[a3 + 14]
                                                                if t1 == 8 then
                                                                    s_bpf = 1
                                                                elseif t1 == 16 then
                                                                    s_bpf = 2
                                                                elseif t1 == 24 then
                                                                    s_bpf = 3
                                                                elseif t1 == 32 then
                                                                    s_bpf = 4
                                                                else
                                                                    s_flags = 0
                                                                    a5 = 0
                                                                end
                                                                if a5 ~= 0 then
                                                                    mem64[stack + frame.bps] = t1
                                                                    // bytes_per_frame = channels * (bps / 8)
                                                                    s_bpf *= t0
                                                                    // Check block_align at +12 matches bytes_per_frame
                                                                    t0 = mem16[a3 + 12]
                                                                    if t0 ~= s_bpf then
                                                                        s_flags = 0
                                                                        a5 = 0
                                                                    else
                                                                        s_flags |= 1
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            else
                                                // Check "data" (0x61746164 LE)
                                                movi @t1, 0x61746164
                                                if t0:32 == t1:32 then
                                                    t0 = s_flags
                                                    t0 &= 2
                                                    if t0 == 0 then
                                                        mem64[stack + frame.doff] = s_pos
                                                        mem64[stack + frame.dlen] = a4
                                                        s_flags |= 2
                                                    end
                                                end
                                            end

                                            if a5 ~= 0 then
                                                s_pos += a4
                                                // RIFF word-alignment padding for odd chunk sizes
                                                t0 = a4
                                                t0 &= 1
                                                if t0 ~= 0 then
                                                    if s_pos <u s_end then
                                                        s_pos += 1
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end

                                // Require both "fmt " (bit 0) and "data" (bit 1)
                                if s_flags == 3 then
                                    a0 = mem64[stack + frame.dlen]
                                    a1 = s_bpf
                                    invoke _udiv64
                                    // Write WavInfo fields
                                    t0 = mem64[stack + frame.audio_fmt]
                                    mem16[s_out + WavInfo.audio_fmt] = t0
                                    t0 = mem64[stack + frame.channels]
                                    mem16[s_out + WavInfo.channels] = t0
                                    t0 = mem64[stack + frame.bps]
                                    mem16[s_out + WavInfo.bits_per_sample] = t0
                                    t0 = 0
                                    mem16[s_out + WavInfo._pad] = t0
                                    t0 = mem64[stack + frame.srate]
                                    mem32[s_out + WavInfo.sample_rate] = t0:32
                                    mem32[s_out + WavInfo.num_frames] = r0:32
                                    t0 = mem64[stack + frame.doff]
                                    mem64[s_out + WavInfo.data_off] = t0
                                    t0 = mem64[stack + frame.dlen]
                                    mem64[s_out + WavInfo.data_len] = t0
                                    t0 = 1
                                    mem64[stack + frame.ok] = t0
                                end
                            end
                        end
                    end
                end
            end

            r0 = mem64[stack + frame.ok]
        end
        ret
    end

// wav_write_header(dst: *u8, dst_cap: usize, sample_rate: u32, channels: u32, bits_per_sample: u32, num_frames: u32) -> (usize, bool)
wav_write_header:
    do
        let dst @ abi.arg0, cap @ abi.arg1, srate @ abi.arg2
        let chans @ abi.arg3, bps @ abi.arg4, frames @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_dst @ abi.s0, s_srate @ abi.s1, s_ch @ abi.s2, s_bps @ abi.s3

        frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_dst = dst
            s_srate:32 = srate:32
            s_ch:32 = chans:32
            s_bps:32 = bps:32
            t0:32 = frames:32

            // Validate parameters
            if cap <u 44 then
                t0 = 0
                t1 = 0
            elseif s_srate == 0 then
                t0 = 0
                t1 = 0
            elseif s_ch == 0 then
                t0 = 0
                t1 = 0
            elseif s_ch >u 8 then
                t0 = 0
                t1 = 0
            else
                // Validate bits_per_sample in {8, 16, 24, 32}
                if s_bps == 8 then
                    t1 = 1
                elseif s_bps == 16 then
                    t1 = 2
                elseif s_bps == 24 then
                    t1 = 3
                elseif s_bps == 32 then
                    t1 = 4
                else
                    t1 = 0
                end

                if t1 == 0 then
                    t0 = 0
                else
                    // block_align = channels * (bps / 8)
                    t1 *= s_ch
                    // data_size = num_frames * block_align (t0 = num_frames)
                    t0 *= t1
                    // byte_rate = sample_rate * block_align
                    cap = s_srate
                    cap *= t1
                    // Check byte_rate <= 0xffffffff and data_size + 36 <= 0xffffffff
                    srate = cap
                    srate >>= 32
                    chans = t0
                    chans += 36
                    bps = chans
                    bps >>= 32

                    if srate ~= 0 then
                        t0 = 0
                        t1 = 0
                    elseif bps ~= 0 then
                        t0 = 0
                        t1 = 0
                    else
                        // Write canonical 44-byte RIFF/WAVE PCM header
                        movi @frames, 0x46464952        // "RIFF"
                        mem32[s_dst] = frames:32
                        mem32[s_dst + 4] = chans:32     // 36 + data_size
                        movi @frames, 0x45564157        // "WAVE"
                        mem32[s_dst + 8] = frames:32
                        movi @frames, 0x20746d66        // "fmt "
                        mem32[s_dst + 12] = frames:32
                        frames = 16
                        mem32[s_dst + 16] = frames:32   // fmt chunk size = 16
                        frames = WAV_FMT_PCM
                        mem16[s_dst + 20] = frames      // audio_format = 1 (PCM)
                        mem16[s_dst + 22] = s_ch        // num_channels
                        mem32[s_dst + 24] = s_srate:32  // sample_rate
                        mem32[s_dst + 28] = cap:32      // byte_rate
                        mem16[s_dst + 32] = t1          // block_align
                        mem16[s_dst + 34] = s_bps       // bits_per_sample
                        movi @frames, 0x61746164        // "data"
                        mem32[s_dst + 36] = frames:32
                        mem32[s_dst + 40] = t0:32       // data_size
                        t0 = 44
                        t1 = 1
                    end
                end
            end
            r0 = t0
            r1 = t1
        end
        ret
    end

// pcm_mix_i16(dst: *i16, src: *const i16, num_samples: usize, gain_q15: i32)
pcm_mix_i16:
    do
        let dst @ abi.arg0, src @ abi.arg1, cnt @ abi.arg2, gain @ abi.arg3
        let max_v @ abi.arg4, min_v @ abi.arg5
        let sv @ abi.t0, dv @ abi.t1

        gain = sext32(gain)
        max_v = 32767
        min_v = -32768

        while cnt ~= 0 do
            sv = smem16[src]
            sv *= gain
            sv >>>= 15
            dv = smem16[dst]
            dv += sv
            if dv >s max_v then
                dv = max_v
            elseif dv <s min_v then
                dv = min_v
            end
            mem16[dst] = dv
            dst += 2
            src += 2
            cnt -= 1
        end
        ret
    end

end
