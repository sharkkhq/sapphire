// Whismur: shared worker descriptors. All pointers are borrowed.
module_version 1, 0, 0

struct Lane, layout=c
	mixer: ptr // initialized audio/types.Mixer, private to this worker
	output: u64 // interleaved f32 scratch
	capacity: usize // scratch samples, not frames
	commands: ptr // optional private whismur_commands.Queue
	rendered: usize // worker-owned until join
	_padding: u8[24] // keep adjacent workers' writes on separate cache lines
end
assert Lane.SIZE == 64

struct Engine, layout=c
	lanes: ptr
	count: usize
	channels: u32
	sample_rate: u32
	frames: usize // zero between blocks
	position: u64 // completed frames
end
assert Engine.SIZE == 40
