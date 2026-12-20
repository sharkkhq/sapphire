// std/abi/whpx.asm — Layer 0: Windows Hypervisor Platform (WinHvPlatform.dll) ABI (0 bytes emitted)
// Supports win64_x64 and win64_a64 partitions and virtual processors.
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- HRESULT Status Codes ----
WHV_S_OK          = 0 // advise:ignore enum-opportunity
WHV_E_NOTIMPL     = 0x80004001
WHV_E_INVALIDARG  = 0x80070057
WHV_E_UNSUPPORTED = 0x80370300

// ---- GPA Mapping Flags (WHV_MAP_GPA_RANGE_FLAGS) ----
WHV_MAP_GPA_READ        = 1 // advise:ignore enum-opportunity
WHV_MAP_GPA_WRITE       = 2
WHV_MAP_GPA_EXEC        = 4
WHV_MAP_GPA_TRACK_DIRTY = 8

// ---- Partition Property Codes ----
WHV_PROP_PROCESSOR_COUNT = 0x00001000 // advise:ignore enum-opportunity
WHV_PROP_LOCAL_APIC_MODE = 0x00001005

// ---- Exit Reasons (WHV_RUN_VP_EXIT_REASON) ----
enum WhvExitReason
	NONE              = 0x00000000
	MEMORY_ACCESS     = 0x00000001
	IO_PORT_ACCESS    = 0x00000002
	UNRECOVERABLE_EXC = 0x00000004
	INVALID_VP_REG    = 0x00000005
	UNSUPPORTED_FEAT  = 0x00000006
	INTERRUPT_WINDOW  = 0x00000007
	X64_HALT          = 0x00000008
	X64_APIC_EOI      = 0x00000009
	X64_MSR_ACCESS    = 0x00001000
	X64_CPUID         = 0x00001001
	EXCEPTION         = 0x00001002
	CANCELED          = 0x00002001
end

// ---- x64 Register Names (WHV_REGISTER_NAME) ----
WHV_X64_REG_RAX    = 0x00000000 // advise:ignore enum-opportunity
WHV_X64_REG_RCX    = 0x00000001
WHV_X64_REG_RDX    = 0x00000002
WHV_X64_REG_RBX    = 0x00000003
WHV_X64_REG_RSP    = 0x00000004
WHV_X64_REG_RBP    = 0x00000005
WHV_X64_REG_RSI    = 0x00000006
WHV_X64_REG_RDI    = 0x00000007
WHV_X64_REG_R8     = 0x00000008
WHV_X64_REG_R15    = 0x0000000F
WHV_X64_REG_RIP    = 0x00000010
WHV_X64_REG_RFLAGS = 0x00000011
WHV_X64_REG_CR0    = 0x0000002C // advise:ignore enum-opportunity
WHV_X64_REG_CR2    = 0x0000002D
WHV_X64_REG_CR3    = 0x0000002E
WHV_X64_REG_CR4    = 0x0000002F
WHV_X64_REG_EFER   = 0x00002001

// ---- Structs ----

struct WhvRegisterValue, layout=c
	lo: u64
	hi: u64
end
assert WhvRegisterValue.SIZE == 16

struct WhvInterruptControl, layout=c
	flags:       u64
	destination: u32
	vector:      u32
end
assert WhvInterruptControl.SIZE == 16

struct WhvRunVpExitContext, layout=c
	exit_reason: u32
	_rsv0:       u32
	vp_rip:      u64
	vp_rflags:   u64
	vp_cs_sel:   u16
	vp_cpl:      u8
	_rsv1:       u8
	_rsv2:       u32
	p0:          u64
	p1:          u64
	p2:          u64
	p3:          u64
	_pad_tail0:  u64
	_pad_tail1:  u64
	_pad_tail2:  u64
	_pad_tail3:  u64
	_pad_tail4:  u64
	_pad_tail5:  u64
	_pad_tail6:  u64
	_pad_tail7:  u64
end
assert WhvRunVpExitContext.SIZE == 128
assert WhvRunVpExitContext.p0 == 32
