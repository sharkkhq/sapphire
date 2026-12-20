// std/abi/kvm.asm — Layer 0: Linux KVM UAPI Constants & C-Layout Structs (0 bytes emitted)
// Verified against /usr/include/linux/kvm.h and /usr/include/x86_64-linux-gnu/asm/kvm.h.
// Prefix-free exports: callers write kvm.CREATE_VM, kvm.RUN, kvm.CAP_IRQCHIP.
// Dependencies: none (genuinely freestanding)

module_version 1, 0, 0

// ---- KVM API Version & Extensions ----
API_VERSION = 12

CAP_IRQCHIP        = 0 // advise:ignore enum-opportunity
CAP_HLT            = 1
CAP_USER_MEMORY    = 3
CAP_SET_TSS_ADDR   = 4
CAP_EXT_CPUID      = 7
CAP_NR_VCPUS       = 9
CAP_IRQFD          = 32
CAP_IOEVENTFD      = 36
CAP_ONE_REG        = 70
CAP_ARM_PSCI_0_2   = 102
CAP_SPLIT_IRQCHIP  = 121
CAP_DIRTY_LOG_RING = 192

// ---- Device / VM / vCPU Ioctl Numbers ----
GET_API_VERSION        = 0xAE00 // advise:ignore enum-opportunity
CREATE_VM              = 0xAE01
CHECK_EXTENSION        = 0xAE03
GET_VCPU_MMAP_SIZE     = 0xAE04
GET_SUPPORTED_CPUID    = 0xC008AE05
CREATE_VCPU            = 0xAE41
GET_DIRTY_LOG          = 0x4010AE42
SET_USER_MEMORY_REGION = 0x4020AE46
SET_TSS_ADDR           = 0xAE47
SET_IDENTITY_MAP_ADDR  = 0x4008AE48
CREATE_IRQCHIP         = 0xAE60
IRQ_LINE               = 0x4008AE61
IRQFD                  = 0x4020AE76
IOEVENTFD              = 0x4040AE79
RUN                    = 0xAE80
GET_REGS               = 0x8090AE81
SET_REGS               = 0x4090AE82
GET_SREGS              = 0x8138AE83
SET_SREGS              = 0x4138AE84
SET_CPUID2             = 0x4008AE90
GET_MP_STATE           = 0x8004AE98
SET_MP_STATE           = 0x4004AE99
SET_GUEST_DEBUG        = 0x4048AE9B
ENABLE_CAP             = 0x4068AEA3
GET_ONE_REG            = 0x4010AEAB
SET_ONE_REG            = 0x4010AEAC
ARM_VCPU_INIT          = 0x4020AEAE
ARM_PREFERRED_TARGET   = 0x8020AEAF
CREATE_DEVICE          = 0xC00CAEE0

// ---- Memory Slot Flags ----
MEM_LOG_DIRTY_PAGES = 1 // advise:ignore enum-opportunity
MEM_READONLY        = 2

// ---- IRQFD / IOEVENTFD Flags ----
IRQFD_FLAG_DEASSIGN = 1 // advise:ignore enum-opportunity
IRQFD_FLAG_RESAMPLE = 2

IOEVENTFD_FLAG_DATAMATCH = 1 // advise:ignore enum-opportunity
IOEVENTFD_FLAG_PIO       = 2
IOEVENTFD_FLAG_DEASSIGN  = 4

// ---- Exit Reasons ----
enum KvmExit
	UNKNOWN      = 0
	EXCEPTION    = 1
	IO           = 2
	HYPERCALL    = 3
	DEBUG        = 4
	HLT          = 5
	MMIO         = 6
	IRQ_WINDOW   = 7
	SHUTDOWN     = 8
	FAIL_ENTRY   = 9
	INTR         = 10
	INTERNAL_ERR = 17
	SYSTEM_EVENT = 24
	DIRTY_RING   = 31
end

EXIT_IO_IN  = 0 // advise:ignore enum-opportunity
EXIT_IO_OUT = 1

SYSTEM_EVENT_SHUTDOWN = 1 // advise:ignore enum-opportunity
SYSTEM_EVENT_RESET    = 2
SYSTEM_EVENT_CRASH    = 3

// ---- Device Types (ARM VGIC) ----
DEV_TYPE_ARM_VGIC_V2  = 5 // advise:ignore enum-opportunity
DEV_TYPE_ARM_VGIC_V3  = 7
DEV_TYPE_ARM_VGIC_ITS = 8

// ---- Guest Debug Flags ----
GUESTDBG_ENABLE     = 1 // advise:ignore enum-opportunity
GUESTDBG_SINGLESTEP = 2

// ---- ARM64 GET/SET_ONE_REG Canonical IDs ----
REG_ARM64_CORE_X0     = 0x6030000000100000
REG_ARM64_CORE_SP     = 0x603000000010003E
REG_ARM64_CORE_PC     = 0x6030000000100040
REG_ARM64_CORE_PSTATE = 0x6030000000100042
REG_ARM64_CORE_SP_EL1 = 0x6030000000100044
REG_ARM64_SYS_SCTLR   = 0x603000000013C080
REG_ARM64_SYS_TTBR0   = 0x603000000013C100
REG_ARM64_SYS_TTBR1   = 0x603000000013C101
REG_ARM64_SYS_TCR     = 0x603000000013C102
REG_ARM64_SYS_VBAR    = 0x603000000013C600

// ---- KVM UAPI Structs ----

struct KvmUserspaceMemoryRegion, layout=c
	slot:            u32
	flags:           u32
	guest_phys_addr: u64
	memory_size:     u64
	userspace_addr:  u64
end
assert KvmUserspaceMemoryRegion.SIZE == 32
assert KvmUserspaceMemoryRegion.guest_phys_addr == 8
assert KvmUserspaceMemoryRegion.userspace_addr == 24

struct KvmDirtyLog, layout=c
	slot:         u32
	_pad:         u32
	dirty_bitmap: u64
end
assert KvmDirtyLog.SIZE == 16
assert KvmDirtyLog.dirty_bitmap == 8

struct KvmIrqLevel, layout=c
	irq:   u32
	level: u32
end
assert KvmIrqLevel.SIZE == 8

struct KvmIrqfd, layout=c
	fd:         u32
	gsi:        u32
	flags:      u32
	resamplefd: u32
	_pad0:      u64
	_pad1:      u64
end
assert KvmIrqfd.SIZE == 32
assert KvmIrqfd.resamplefd == 12

struct KvmIoeventfd, layout=c
	datamatch: u64
	addr:      u64
	len:       u32
	fd:        i32
	flags:     u32
	_pad0:     u32
	_pad1:     u64
	_pad2:     u64
	_pad3:     u64
	_pad4:     u64
end
assert KvmIoeventfd.SIZE == 64
assert KvmIoeventfd.fd == 20
assert KvmIoeventfd.flags == 24

struct KvmCreateDevice, layout=c
	dev_type: u32
	fd:       u32
	flags:    u32
end
assert KvmCreateDevice.SIZE == 12

struct KvmOneReg, layout=c
	id:   u64
	addr: u64
end
assert KvmOneReg.SIZE == 16

struct KvmMpState, layout=c
	mp_state: u32
end
assert KvmMpState.SIZE == 4

struct KvmVcpuInit, layout=c
	target: u32
	feat0:  u32
	feat1:  u32
	feat2:  u32
	feat3:  u32
	feat4:  u32
	feat5:  u32
	feat6:  u32
end
assert KvmVcpuInit.SIZE == 32

struct KvmRegs, layout=c
	g_rax:    u64
	g_rbx:    u64
	g_rcx:    u64
	g_rdx:    u64
	g_rsi:    u64
	g_rdi:    u64
	g_rsp:    u64
	g_rbp:    u64
	g_r8:     u64
	g_r9:     u64
	g_r10:    u64
	g_r11:    u64
	g_r12:    u64
	g_r13:    u64
	g_r14:    u64
	g_r15:    u64
	g_rip:    u64
	g_rflags: u64
end
assert KvmRegs.SIZE == 144
assert KvmRegs.g_rip == 128
assert KvmRegs.g_rflags == 136

struct KvmSegment, layout=c
	base:     u64
	limit:    u32
	selector: u16
	seg_type: u8
	present:  u8
	dpl:      u8
	db:       u8
	s_bit:    u8
	l_bit:    u8
	g_bit:    u8
	avl:      u8
	unusable: u8
	_pad:     u8
end
assert KvmSegment.SIZE == 24
assert KvmSegment.unusable == 22

struct KvmDtable, layout=c
	base:  u64
	limit: u16
	_pad0: u16
	_pad1: u16
	_pad2: u16
end
assert KvmDtable.SIZE == 16

struct KvmSregs, layout=c
	seg_cs:    KvmSegment
	seg_ds:    KvmSegment
	seg_es:    KvmSegment
	seg_fs:    KvmSegment
	seg_gs:    KvmSegment
	seg_ss:    KvmSegment
	seg_tr:    KvmSegment
	seg_ldt:   KvmSegment
	dt_gdt:    KvmDtable
	dt_idt:    KvmDtable
	cr0:       u64
	cr2:       u64
	cr3:       u64
	cr4:       u64
	cr8:       u64
	efer:      u64
	apic_base: u64
	irq_bmp0:  u64
	irq_bmp1:  u64
	irq_bmp2:  u64
	irq_bmp3:  u64
end
assert KvmSregs.SIZE == 312
assert KvmSregs.dt_gdt == 192
assert KvmSregs.dt_idt == 208
assert KvmSregs.cr0 == 224
assert KvmSregs.efer == 264
assert KvmSregs.apic_base == 272

struct KvmGuestDebug, layout=c
	control: u32
	_pad:    u32
	dr0:     u64
	dr1:     u64
	dr2:     u64
	dr3:     u64
	dr4:     u64
	dr5:     u64
	dr6:     u64
	dr7:     u64
end
assert KvmGuestDebug.SIZE == 72

struct KvmRunHead, layout=c
	request_interrupt_window:      u8
	immediate_exit:                u8
	_pad0:                         u16
	_pad1:                         u32
	exit_reason:                   u32
	ready_for_interrupt_injection: u8
	if_flag:                       u8
	flags:                         u16
	cr8:                           u64
	apic_base:                     u64
	u_w0:                          u64
	u_w1:                          u64
	u_w2:                          u64
	u_w3:                          u64
end
assert KvmRunHead.SIZE == 64
assert KvmRunHead.exit_reason == 8
assert KvmRunHead.apic_base == 24
assert KvmRunHead.u_w0 == 32
assert KvmRunHead.u_w1 == 40
assert KvmRunHead.u_w2 == 48
