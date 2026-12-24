module_version 1, 0, 0

import "std/bifrost/types.asm" as bt

// Discovery and opened devices must advertise the same implemented operations.
_common = bt.CapFlags.BDA | bt.CapFlags.BINDLESS | bt.CapFlags.GFX | bt.CapFlags.HDR16F | bt.CapFlags.BCN
_views = _common | bt.CAP_MIP_VIEWS | bt.CAP_INDEXED | bt.CAP_DRAW_INDIRECT | bt.CAP_DISPATCH_INDIRECT
CPU = _views | bt.CapFlags.SW_EXEC | bt.CapFlags.ASTC
AMD = _views | bt.CAP_DEVICE_DRAW_COUNT | bt.CapFlags.ASYNC_COMPUTE | bt.CapFlags.DMABUF | bt.CapFlags.TIMESTAMPS
