// Shared on-disk lock protocol. All offsets are independent of handle width.
module_version 1, 0, 0

LABEL_CAP    = 64
LABEL_MAX    = 63
MARKER_OFF   = 8
MARKER_LEN   = 1
META_OFF     = 64
META_SIZE    = 96
META_MAGIC   = 0x314B4F4C50414853      // "SHAPLOK1" little-endian
META_VERSION = 2                       // v2: checksum + separate publication marker
POLL_NS      = 2000000                 // 2 ms retry interval

struct Record, layout=c
	magic:       u64            // +0
	version:     u32            // +8
	label_len:   u32            // +12
	pid:         u32            // +16
	checksum:    u32            // +20 FNV-1a over bytes [0..19] + [24..95]
	acquired_ns: u64            // +24
	label:       u8[64]         // +32
end
assert Record.SIZE == META_SIZE
assert Record.magic == 0
assert Record.version == 8
assert Record.label_len == 12
assert Record.pid == 16
assert Record.checksum == 20
assert Record.acquired_ns == 24
assert Record.label == 32
