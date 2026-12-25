# Whismur: freestanding audio mixing

`std/audio/whismur.asm` schedules one or more independent `mixer.asm` instances on a common sample clock. It has no device, OS, heap, worker pool or global state. The host supplies memory, enables floating point (including saving registers on context switches), and starts each block from a hardware period, an offline loop or a worker scheduler. Use the same FP environment on every worker.

## Storage and ownership

1. Allocate one `whismur_types.Engine` and an array of `whismur_types.Lane`. For each lane call `mixer.init` with a separate `types.Mixer` and `types.MixerConfig`. Use the same nonzero rate and channel count throughout. Voice and bus capacities are independent. Provide `voice_cap` Voice records, `bus_cap` Bus records and at least `(bus_cap + 1) * channels` work floats. Multiply the latter by the block length to avoid sub-blocking.
2. Set each Lane's `mixer`, `output` (interleaved f32 scratch), `capacity` (number of floats) and `commands` (zero or a private initialized queue). All mutable storage, including effect, decoder and callback state, must be disjoint across lanes and from the final destination. Only immutable source data may be shared. Keep these descriptors and allocations stable until workers stop. Call `whismur.init(engine, lanes, count)` before rendering.
3. Configure buses, insert effects and start voices directly before dispatch. Each lane is a separate routing graph: put voices sharing an effect or solo group on the same lane. The default mixer limiter acts **per lane**; use `mixer.set_master_flags(mixer, 0, 0)` for linear summation. The final reducer ignores nonfinite inputs, sums in ascending lane order and clamps once to [-1, 1]. Reordering lanes or changing the graph can change rounding and sound.

## Scheduling

For a single worker call `render(engine, destination, capacity_in_samples, frames)`. For parallel workers:

```text
begin_block(engine, frames)
dispatch one render_lane(engine, index) per lane, in any order
join all dispatched workers
finish_block(engine, destination, capacity_in_samples)
```

Check every return: 0 is success, otherwise `types.Status`. Frames are nonzero u32. The coordinator alone calls begin/finish. Dispatch must publish the prepared descriptors to workers; join must acquire their writes. **Never concurrently dispatch the same lane, poll finish instead of joining, or mix serial and parallel calls on an open block.** A duplicate completed lane returns BUSY. After joining, NEED_MORE means some lanes are still missing. Render only those lanes. A short destination returns BUFFER; retry finish without re-rendering. `Engine.position` advances only after a successful finish, in frames modulo 2^64. Lane voice cursors already advanced during render.

## Independent hosted playback

`std/os/whismur.asm` is the optional Layer 2 player. It runs `render` on a dedicated thread (all lanes serially), not on the application or graphics clock. The freestanding engine above still has no OS dependencies. See `tests/test_whismur_player.asm` for a complete Linux executable and region list.

1. Open an `os/audio.AudioStream` for interleaved `FMT_PCM_F32` at the engine rate and channel count. Use a paced backend: Linux can use PipeWire's PulseAudio socket directly, without a playback subprocess. A custom `AudioProcs.write` must return zero when full, not discard samples. Keep callbacks bounded and nonblocking.
2. Zero a `Player`, set `engine`, `stream`, `frames` per render, `output` (separate f32 scratch), `samples` (scratch capacity) and `poll_ns` (positive sleep between retries when full). For example, try 128 frames at 48 kHz, a 256-frame device ring and 250000 ns polling. Longer sleeps reduce wakeups but increase the risk of starvation. The worker retains at most one partial block beyond the device ring; backend and hardware buffers add latency.
3. Call `start(player, stack_desc)` with an `os/thread.ThreadStack`. On Linux supply at least 16 KiB of dedicated stack, more for callbacks and signal handlers (the fixture uses 64 KiB). Check for zero before publishing commands. One control thread owns start/stop. Until joined, do not mutate the player, engine, device or scratch. Use the lane queues for control and `status(player)` for asynchronous errors. Decode and feed streams independently if playback must survive a stalled application.
4. Stop submitting, then call `stop(player)` even after a worker error. A nonzero join result means storage is still borrowed; retry. After a successful join, check `status` for render errors or `Status.IO`, then close the stream. Stop is immediate, not a drain: the unsubmitted tail is discarded and queued commands may remain pending. Drain before stopping if required; never wait for completions after shutdown. Reinitialize abandoned queues before reusing their storage.

Run `python3 tools/bench_whismur.py` on Linux for 48 kHz stereo looping PCM throughput, simulated device pacing and command completion timing. `--native` also sends silence through the default backend. The fast sink measures successive delivery intervals including mixing and output copies. The paced sink grants one block per period; lateness is relative to the first delivery. Command probes measure submission to observed completion, not speaker latency. Native frame counts include initial buffering; neither these nor synthetic deadlines measure hardware underruns.

## Control and playback

`whismur_commands.init(queue, storage, capacity, max_drain)` uses a 64-byte aligned Queue and `capacity * Command.SIZE` bytes of separate storage. Capacity is a power of two from 2 through 2^31 (SPSC cursor arithmetic). One producer per queue; each worker drains at most `max_drain` commands at the start of its lane (zero selects queue capacity). A full queue returns BUSY without changing the completion. Submit related commands before dispatch for a common boundary. For exact initial offsets, call `mixer.play_pcm` and `mixer.voice_set_start_delay` directly before dispatch. A queued `DELAY_VOICE` needs a handle; waiting for a play completion can miss the first block. The queue does not synchronize different lanes.

Use `submit_play_pcm`, `submit_play_stream`, `submit_play_callback`, `submit_voice` or `submit_bus` with a distinct Completion per outstanding command. Check submission status before waiting for `completion_ready`; then read `completion_status` and `completion_result` (play handle). A handle is local to its lane. VoiceCommand and BusCommand carry the corresponding mixer operation's arguments after the handle or bus ID in `value0`, `value1` (master operations ignore bus ID). Pass gains, pan and pitch as f32 bit patterns. Descriptors are copied; **pointees are not**. Keep PCM, callbacks, channel gains and decoder storage alive until playback stops, not just until command acceptance. Keep meter output private until completion, and effects alive until detached. Stop producers and drain all outstanding requests before reclaiming storage. Never block a render worker waiting for a completion. Decode ahead outside the mixer if a decoder or callback could block or allocate.

For an independent output clock, emit `atomic.text`, `stream.text` and `whismur_output.text` once each. Set `frame_bytes = channels * 4`. Use `whismur_output.init` with a matching interleaved f32 AudioFormat, a PcmRing and power-of-two frame storage. `publish` returns the entire frame count or zero; retain and retry the same block on backpressure. `consume` returns real frames and fills missing samples with silence. The device side owns format conversion, DMA/cache synchronization and interrupts. Keep the mixed queue short: at 48 kHz each queued 256-frame block adds 5.33 ms, independent of decoded source buffering.

See `tests/test_std_whismur.asm` for a complete two-worker example with explicit region placement. Run `bash tests/test_std_whismur.sh` from the repository root.
