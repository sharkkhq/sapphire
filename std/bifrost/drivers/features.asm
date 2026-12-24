module_version 1, 0, 0

import "std/bifrost/types.asm" as bt

// Discovery and opened devices must advertise the same implemented operations.
_addressing = bt.CapFlags.BDA | bt.CapFlags.BINDLESS
_graphics = _addressing | bt.CapFlags.GFX
_native = _graphics | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS
_indirect = bt.CAP_INDEXED | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT
_sampled = _indirect | bt.CAP_MIP_VIEWS | bt.CapFlags.HDR16F | bt.CapFlags.BCN
_replay = _graphics | bt.CAP_DRAW_INDIRECT | bt.CapFlags.TIMESTAMPS | bt.CapFlags.BCN | bt.CapFlags.ASTC

CPU = _graphics | _sampled | bt.CAP_INLINE_COMPUTE | bt.CapFlags.SW_EXEC | bt.CapFlags.ASTC
AMD = _native | _sampled | bt.CAP_INLINE_COMPUTE | bt.CAP_DEVICE_DRAW_COUNT | bt.CAP_WORKGROUP_SHARED | bt.CAP_DEVICE_GRID
INTEL = _native | bt.CAP_INDEXED | bt.CapFlags.BCN
NVIDIA = _native | bt.CapFlags.DISCRETE
METAL = _replay | bt.CAP_INDEXED | bt.CAP_INLINE_COMPUTE | bt.CapFlags.HDR16F
SIM = _addressing | _indirect | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.HDR16F | bt.CapFlags.TIMESTAMPS | bt.CapFlags.SW_EXEC
if_abi aapcs64
	ADRENO = _replay | bt.CAP_INDEXED | bt.CapFlags.HOST_WC
else
	ADRENO = _replay | bt.CAP_INDEXED
end
