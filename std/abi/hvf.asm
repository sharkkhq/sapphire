// std/abi/hvf.asm — Layer 0: macOS Hypervisor.framework ABI Constants & Structs (0 bytes emitted)
// Supports both Apple Silicon (darwin_a64) and Intel Mac VMX (darwin_x64).
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- Return Codes (hv_return_t, i32) ----
HV_SUCCESS      = 0 // advise:ignore enum-opportunity
HV_ERROR        = 0xFAE94001
HV_BUSY         = 0xFAE94002
HV_BAD_ARGUMENT = 0xFAE94003
HV_NO_RESOURCES = 0xFAE94005
HV_NO_DEVICE    = 0xFAE94006
HV_DENIED       = 0xFAE94007
HV_UNSUPPORTED  = 0xFAE9400F

// ---- Guest Physical Memory Permissions ----
HV_MEMORY_READ  = 1 // advise:ignore enum-opportunity
HV_MEMORY_WRITE = 2
HV_MEMORY_EXEC  = 4

// ---- ARM64 Exit Reasons (hv_exit_reason_t) ----
enum HvExitReason
	CANCELED      = 0
	EXCEPTION     = 1
	VTIMER_ACTIVE = 2
	UNKNOWN       = 3
end

// ---- ARM64 Core Registers (hv_reg_t) ----
HV_REG_X0   = 0 // advise:ignore enum-opportunity
HV_REG_X30  = 30 // advise:ignore enum-opportunity
HV_REG_PC   = 31
HV_REG_FPCR = 32
HV_REG_FPSR = 33
HV_REG_CPSR = 34

// ---- ARM64 System Registers (hv_sys_reg_t) ----
HV_SYS_REG_SCTLR_EL1 = 0xC080 // advise:ignore enum-opportunity
HV_SYS_REG_TTBR0_EL1 = 0xC100
HV_SYS_REG_TTBR1_EL1 = 0xC101
HV_SYS_REG_TCR_EL1   = 0xC102
HV_SYS_REG_SPSR_EL1  = 0xC200
HV_SYS_REG_ELR_EL1   = 0xC201
HV_SYS_REG_SP_EL0    = 0xC208
HV_SYS_REG_SP_EL1    = 0xE208
HV_SYS_REG_ESR_EL1   = 0xC290
HV_SYS_REG_FAR_EL1   = 0xC300
HV_SYS_REG_MAIR_EL1  = 0xC510
HV_SYS_REG_VBAR_EL1  = 0xC600
HV_SYS_REG_TPIDR_EL0 = 0xDE82
HV_SYS_REG_TPIDR_EL1 = 0xC684
HV_SYS_REG_CNTV_CTL  = 0xDF19
HV_SYS_REG_CNTV_CVAL = 0xDF1A

// ---- ARM64 Interrupt Types ----
HV_INTERRUPT_IRQ = 0 // advise:ignore enum-opportunity
HV_INTERRUPT_FIQ = 1

// ---- Intel Mac VMX Exit Reasons (subset) ----
HV_VMX_EXIT_TRIPLE   = 2 // advise:ignore enum-opportunity
HV_VMX_EXIT_HLT      = 12
HV_VMX_EXIT_IO       = 30
HV_VMX_EXIT_EPT_VIOL = 48

// ---- Apple Silicon hv_vcpu_exit_t Layout (40 bytes) ----
struct HvVcpuExitException, layout=c
	syndrome:         u64
	virtual_address:  u64
	physical_address: u64
end
assert HvVcpuExitException.SIZE == 24

struct HvVcpuExit, layout=c
	reason:    u32
	_pad:      u32
	exception: HvVcpuExitException
	_rsv0:     u64
end
assert HvVcpuExit.SIZE == 40
assert HvVcpuExit.exception == 8
