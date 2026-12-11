// tools/defogger/descriptions/hw_regs.asm — KHD v1 Non-GPU Platform & Peripheral Hardware Tables
// Zero bytes on import; embed via `emit hwkhd.khd_image` (position-independent KHD v1 binary image).
// Covers: PCIe Config/ECAM & MSI-X, VirtIO 1.x MMIO, NVMe, xHCI/USB, Intel e1000e/igb/igc,
// Realtek r8169/r8125, ARM GICv3, x86 x2APIC/IOAPIC/HPET, PL011 UART, and 16550 UART.

import "defogger/desc/schema.asm" as khd

HW_DEV_COUNT   = 10
HW_SPACE_COUNT = 10
HW_REG_COUNT   = 86
HW_FIELD_COUNT = 78

region khd_image, align=8

image:
	// ---- KHD v1 Header (32 bytes) ----
	dword khd.MAGIC
	word  khd.VER_MAJOR, khd.VER_MINOR
	dword image_end - image
	dword khd.FLAG_REGS_SORTED
	dword 4                                     // dir_count (DEVICE, SPACE, REG, FIELD)
	dword .sec_dir - image
	dword .sec_str - image
	dword .sec_str_end - .sec_str

	// ---- Directory (4 * 16 = 64 bytes) ----
.sec_dir:
	dword khd.KIND_DEVICE, HW_DEV_COUNT,   .sec_dev - image,    khd.KhdDevice.SIZE
	dword khd.KIND_SPACE,  HW_SPACE_COUNT, .sec_space - image,  khd.KhdSpace.SIZE
	dword khd.KIND_REG,    HW_REG_COUNT,   .sec_regs - image,   khd.KhdReg.SIZE
	dword khd.KIND_FIELD,  HW_FIELD_COUNT, .sec_fields - image, khd.KhdField.SIZE

	// ---- Devices (10 * 32 bytes) ----
.sec_dev:
	dword .s_sp_pcie - image,    khd.VENDOR_GENERIC, 0x0001, khd.GEN_ALL
	word  0, khd.SPACE_PCIE_CFG
	dword .s_prov - image, 1, 0

	dword .s_sp_virtio - image,  khd.VENDOR_VIRTIO,  0x1040, khd.GEN_ALL
	word  0, khd.SPACE_VIRTIO_MMIO
	dword .s_prov - image, 1, 0

	dword .s_sp_nvme - image,    khd.VENDOR_GENERIC, 0x0108, khd.GEN_ALL
	word  0, khd.SPACE_NVME_MMIO
	dword .s_prov - image, 1, 0

	dword .s_sp_xhci - image,    khd.VENDOR_GENERIC, 0x0c03, khd.GEN_ALL
	word  0, khd.SPACE_XHCI_MMIO
	dword .s_prov - image, 1, 0

	dword .s_sp_intel - image,   khd.VENDOR_INTEL,   0x15f3, khd.GEN_ALL
	word  0, khd.SPACE_INTEL_NIC
	dword .s_prov - image, 1, 0

	dword .s_sp_realtek - image, khd.VENDOR_REALTEK, 0x8125, khd.GEN_ALL
	word  0, khd.SPACE_REALTEK_NIC
	dword .s_prov - image, 1, 0

	dword .s_sp_gicv3 - image,   khd.VENDOR_ARM,     0x0003, khd.GEN_ALL
	word  0, khd.SPACE_ARM_GICV3
	dword .s_prov - image, 1, 0

	dword .s_sp_apic - image,    khd.VENDOR_INTEL,   0x0001, khd.GEN_ALL
	word  0, khd.SPACE_X86_APIC
	dword .s_prov - image, 1, 0

	dword .s_sp_pl011 - image,   khd.VENDOR_ARM,     0x0011, khd.GEN_ALL
	word  0, khd.SPACE_UART_PL011
	dword .s_prov - image, 1, 0

	dword .s_sp_16550 - image,   khd.VENDOR_GENERIC, 0x1655, khd.GEN_ALL
	word  0, khd.SPACE_UART_16550
	dword .s_prov - image, 1, 0

	// ---- Address Spaces (10 * 24 bytes) ----
.sec_space:
	dword khd.SPACE_PCIE_CFG,    .s_sp_pcie - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN | khd.SPACE_F_READ_SAFE

	dword khd.SPACE_VIRTIO_MMIO, .s_sp_virtio - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN

	dword khd.SPACE_NVME_MMIO,   .s_sp_nvme - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN | khd.SPACE_F_READ_SAFE

	dword khd.SPACE_XHCI_MMIO,   .s_sp_xhci - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN | khd.SPACE_F_READ_SAFE

	dword khd.SPACE_INTEL_NIC,   .s_sp_intel - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN

	dword khd.SPACE_REALTEK_NIC, .s_sp_realtek - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN | khd.SPACE_F_READ_SAFE

	dword khd.SPACE_ARM_GICV3,   .s_sp_gicv3 - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN | khd.SPACE_F_PRIVILEGED

	dword khd.SPACE_X86_APIC,    .s_sp_apic - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN | khd.SPACE_F_PRIVILEGED

	dword khd.SPACE_UART_PL011,  .s_sp_pl011 - image
	qword 0
	word  1, 32
	dword khd.SPACE_F_LITTLE_ENDIAN

	dword khd.SPACE_UART_16550,  .s_sp_16550 - image
	qword 0
	word  1, 8
	dword khd.SPACE_F_LITTLE_ENDIAN

	// ---- Registers (strictly sorted ascending by (space_id, offset); 40 bytes each) ----
.sec_regs:
	// === Space 20: PCIe Config/ECAM & MSI-X ===
	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x00
	dword .s_pcie_vid_did - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_W | khd.REG_W1C | khd.REG_READ_SAFE
	qword 0x04
	dword .s_pcie_cmd_sts - image, khd.GEN_ALL, .f_pcie_cmd - image, 5
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x08
	dword .s_pcie_class_rev - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0c
	dword .s_pcie_hdr_type - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x10
	dword .s_pcie_bar0 - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x14
	dword .s_pcie_bar1 - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x34
	dword .s_pcie_cap_ptr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x3c
	dword .s_pcie_int_line - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0xb0
	dword .s_pcie_msix_ctrl - image, khd.GEN_ALL, .f_msix_ctrl - image, 3
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0xb4
	dword .s_pcie_msix_tbl - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_PCIE_CFG
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0xb8
	dword .s_pcie_msix_pba - image, khd.GEN_ALL, 0, 0
	qword 0

	// === Space 21: VirtIO 1.x MMIO / PCI Common Cfg ===
	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x00
	dword .s_vio_magic - image, khd.GEN_ALL, 0, 0
	qword 0x74726976

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x04
	dword .s_vio_ver - image, khd.GEN_ALL, 0, 0
	qword 2

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x08
	dword .s_vio_devid - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x0c
	dword .s_vio_venid - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x10
	dword .s_vio_devfeat - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0x20
	dword .s_vio_drvfeat - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0x30
	dword .s_vio_qsel - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x34
	dword .s_vio_qnum_max - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0x38
	dword .s_vio_qnum - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x44
	dword .s_vio_qready - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0x50
	dword .s_vio_qnotify - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x60
	dword .s_vio_istatus - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W | khd.REG_W1C
	qword 0x64
	dword .s_vio_iack - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x70
	dword .s_vio_status - image, khd.GEN_ALL, .f_vio_status - image, 5
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0x80
	dword .s_vio_qdesc_lo - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0x90
	dword .s_vio_qdrv_lo - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_VIRTIO_MMIO
	word  32, khd.REG_W
	qword 0xa0
	dword .s_vio_qdev_lo - image, khd.GEN_ALL, 0, 0
	qword 0

	// === Space 22: NVMe Controller ===
	dword khd.SPACE_NVME_MMIO
	word  64, khd.REG_R | khd.REG_READ_SAFE
	qword 0x00
	dword .s_nvme_cap - image, khd.GEN_ALL, .f_nvme_cap - image, 4
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x08
	dword .s_nvme_vs - image, khd.GEN_ALL, .f_nvme_vs - image, 3
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0c
	dword .s_nvme_intms - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_W1C | khd.REG_READ_SAFE
	qword 0x10
	dword .s_nvme_intmc - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x14
	dword .s_nvme_cc - image, khd.GEN_ALL, .f_nvme_cc - image, 5
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x1c
	dword .s_nvme_csts - image, khd.GEN_ALL, .f_nvme_csts - image, 3
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x24
	dword .s_nvme_aqa - image, khd.GEN_ALL, .f_nvme_aqa - image, 2
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  64, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x28
	dword .s_nvme_asq - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_NVME_MMIO
	word  64, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x30
	dword .s_nvme_acq - image, khd.GEN_ALL, 0, 0
	qword 0

	// === Space 23: xHCI / USB ===
	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x00
	dword .s_xhci_caplen - image, khd.GEN_ALL, .f_xhci_caplen - image, 2
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x04
	dword .s_xhci_hcs1 - image, khd.GEN_ALL, .f_xhci_hcs1 - image, 3
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x10
	dword .s_xhci_hcc1 - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x20
	dword .s_xhci_usbcmd - image, khd.GEN_ALL, .f_xhci_usbcmd - image, 4
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_W1C | khd.REG_READ_SAFE
	qword 0x24
	dword .s_xhci_usbsts - image, khd.GEN_ALL, .f_xhci_usbsts - image, 4
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  64, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x38
	dword .s_xhci_crcr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  64, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x50
	dword .s_xhci_dcbaap - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x58
	dword .s_xhci_config - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_XHCI_MMIO
	word  32, khd.REG_R | khd.REG_W | khd.REG_W1C | khd.REG_READ_SAFE
	qword 0x420
	dword .s_xhci_portsc - image, khd.GEN_ALL, .f_xhci_portsc - image, 5
	qword 0

	// === Space 24: Intel e1000e / igb / igc ===
	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0000
	dword .s_intel_ctrl - image, khd.GEN_ALL, .f_intel_ctrl - image, 3
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x0008
	dword .s_intel_status - image, khd.GEN_ALL, .f_intel_status - image, 3
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_RC | khd.REG_W1C | khd.REG_READ_EFFECT
	qword 0x00c0
	dword .s_intel_icr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x00d0
	dword .s_intel_ims - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0100
	dword .s_intel_rctl - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0400
	dword .s_intel_tctl - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x2818
	dword .s_intel_rdt - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_INTEL_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x3818
	dword .s_intel_tdt - image, khd.GEN_ALL, 0, 0
	qword 0

	// === Space 25: Realtek r8169 / r8125 ===
	dword khd.SPACE_REALTEK_NIC
	word  8, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x37
	dword .s_rtk_chipcmd - image, khd.GEN_ALL, .f_rtk_cmd - image, 3
	qword 0

	dword khd.SPACE_REALTEK_NIC
	word  16, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x3c
	dword .s_rtk_imr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_REALTEK_NIC
	word  16, khd.REG_R | khd.REG_W1C | khd.REG_READ_SAFE
	qword 0x3e
	dword .s_rtk_isr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_REALTEK_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x40
	dword .s_rtk_txcfg - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_REALTEK_NIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x44
	dword .s_rtk_rxcfg - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_REALTEK_NIC
	word  8, khd.REG_R | khd.REG_READ_SAFE
	qword 0x6c
	dword .s_rtk_physts - image, khd.GEN_ALL, .f_rtk_phy - image, 4
	qword 0

	// === Space 26: ARM GICv3 ===
	dword khd.SPACE_ARM_GICV3
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0000
	dword .s_gicd_ctlr - image, khd.GEN_ALL, .f_gicd_ctlr - image, 4
	qword 0

	dword khd.SPACE_ARM_GICV3
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x0004
	dword .s_gicd_typer - image, khd.GEN_ALL, .f_gicd_typer - image, 2
	qword 0

	dword khd.SPACE_ARM_GICV3
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0014
	dword .s_gicr_waker - image, khd.GEN_ALL, .f_gicr_waker - image, 2
	qword 0

	// === Space 27: x86 x2APIC / IOAPIC / HPET ===
	dword khd.SPACE_X86_APIC
	word  64, khd.REG_R | khd.REG_READ_SAFE
	qword 0x0000
	dword .s_hpet_gcap - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  64, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0010
	dword .s_hpet_gconf - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x0020
	dword .s_apic_id - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x0030
	dword .s_apic_ver - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0080
	dword .s_apic_tpr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_W
	qword 0x00b0
	dword .s_apic_eoi - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  64, khd.REG_R | khd.REG_READ_SAFE
	qword 0x00f0
	dword .s_hpet_main - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x0320
	dword .s_apic_lvt_tmr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x1000
	dword .s_ioapic_sel - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_X86_APIC
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x1010
	dword .s_ioapic_win - image, khd.GEN_ALL, 0, 0
	qword 0

	// === Space 28: ARM PL011 UART ===
	dword khd.SPACE_UART_PL011
	word  32, khd.REG_R | khd.REG_W | khd.REG_RC | khd.REG_READ_EFFECT
	qword 0x00
	dword .s_pl011_dr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_PL011
	word  32, khd.REG_R | khd.REG_READ_SAFE
	qword 0x18
	dword .s_pl011_fr - image, khd.GEN_ALL, .f_pl011_fr - image, 5
	qword 0

	dword khd.SPACE_UART_PL011
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x24
	dword .s_pl011_ibrd - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_PL011
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x2c
	dword .s_pl011_lcrh - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_PL011
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x30
	dword .s_pl011_cr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_PL011
	word  32, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x38
	dword .s_pl011_imsc - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_PL011
	word  32, khd.REG_W | khd.REG_W1C
	qword 0x44
	dword .s_pl011_icr - image, khd.GEN_ALL, 0, 0
	qword 0

	// === Space 29: 16550 UART ===
	dword khd.SPACE_UART_16550
	word  8, khd.REG_R | khd.REG_W | khd.REG_RC | khd.REG_READ_EFFECT
	qword 0x00
	dword .s_u16550_rbr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_16550
	word  8, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x01
	dword .s_u16550_ier - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_16550
	word  8, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x02
	dword .s_u16550_iir - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_16550
	word  8, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x03
	dword .s_u16550_lcr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_16550
	word  8, khd.REG_R | khd.REG_W | khd.REG_READ_SAFE
	qword 0x04
	dword .s_u16550_mcr - image, khd.GEN_ALL, 0, 0
	qword 0

	dword khd.SPACE_UART_16550
	word  8, khd.REG_R | khd.REG_READ_SAFE
	qword 0x05
	dword .s_u16550_lsr - image, khd.GEN_ALL, .f_u16550_lsr - image, 4
	qword 0
.sec_regs_end:
	assert (.sec_regs_end - .sec_regs) == HW_REG_COUNT * 40

	// ---- Register Bitfields (24 bytes each) ----
.sec_fields:
.f_pcie_cmd:
	dword .s_fld_io_en - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_mem_en - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_bm - image
	byte  2, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_intx_dis - image
	byte  10, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_cap_list - image
	byte  20, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_msix_ctrl:
	dword .s_fld_tbl_sz - image
	byte  16, 11
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_fmask - image
	byte  30, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_enable - image
	byte  31, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_vio_status:
	dword .s_fld_ack - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_drv - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_drv_ok - image
	byte  2, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_feat_ok - image
	byte  3, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_failed - image
	byte  7, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_nvme_cap:
	dword .s_fld_mqes - image
	byte  0, 16
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_cqr - image
	byte  16, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_to - image
	byte  24, 8
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_dstrd - image
	byte  32, 4
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_nvme_vs:
	dword .s_fld_ter - image
	byte  0, 8
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_mnr - image
	byte  8, 8
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_mjr - image
	byte  16, 16
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_nvme_cc:
	dword .s_fld_en - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_mps - image
	byte  7, 4
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_shn - image
	byte  14, 2
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_iosqes - image
	byte  16, 4
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_iocqes - image
	byte  20, 4
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_nvme_csts:
	dword .s_fld_rdy - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_cfs - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_shst - image
	byte  2, 2
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_nvme_aqa:
	dword .s_fld_asqs - image
	byte  0, 12
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_acqs - image
	byte  16, 12
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_xhci_caplen:
	dword .s_xhci_caplen - image
	byte  0, 8
	word  khd.FLD_HEX
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_hciver - image
	byte  16, 16
	word  khd.FLD_HEX
	dword khd.GEN_ALL, 0, 0, 0

.f_xhci_hcs1:
	dword .s_fld_maxslots - image
	byte  0, 8
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_maxintrs - image
	byte  8, 11
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_maxports - image
	byte  24, 8
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_xhci_usbcmd:
	dword .s_fld_rs - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_hcrst - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_inte - image
	byte  2, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_hsee - image
	byte  3, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_xhci_usbsts:
	dword .s_fld_hch - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_hse - image
	byte  2, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_eint - image
	byte  3, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_cnr - image
	byte  11, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_xhci_portsc:
	dword .s_fld_ccs - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_ped - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_pr - image
	byte  4, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_pls - image
	byte  5, 4
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_speed - image
	byte  10, 4
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_intel_ctrl:
	dword .s_fld_fd - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_slu - image
	byte  6, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_rst - image
	byte  26, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_intel_status:
	dword .s_fld_fd - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_lu - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_speed - image
	byte  6, 2
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_rtk_cmd:
	dword .s_fld_tx_en - image
	byte  2, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_rx_en - image
	byte  3, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_rst - image
	byte  4, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_rtk_phy:
	dword .s_fld_fd - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_link - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_s100 - image
	byte  3, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_s1000 - image
	byte  4, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_gicd_ctlr:
	dword .s_fld_en_g0 - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_en_g1ns - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_are_ns - image
	byte  4, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_rwp - image
	byte  31, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_gicd_typer:
	dword .s_fld_itlines - image
	byte  0, 5
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_secext - image
	byte  10, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_gicr_waker:
	dword .s_fld_psleep - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_casleep - image
	byte  2, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_pl011_fr:
	dword .s_fld_busy - image
	byte  3, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_rxfe - image
	byte  4, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_txff - image
	byte  5, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_rxff - image
	byte  6, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_txfe - image
	byte  7, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

.f_u16550_lsr:
	dword .s_fld_dr - image
	byte  0, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_oe - image
	byte  1, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_thre - image
	byte  5, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0

	dword .s_fld_temt - image
	byte  6, 1
	word  0
	dword khd.GEN_ALL, 0, 0, 0
.sec_fields_end:
	assert (.sec_fields_end - .sec_fields) == HW_FIELD_COUNT * 24

	// ---- String Pool (NUL-terminated) ----
.sec_str:
.s_prov:          byte "defogger-khd-hw-v1", 0
.s_sp_pcie:       byte "pcie", 0
.s_sp_virtio:     byte "virtio", 0
.s_sp_nvme:       byte "nvme", 0
.s_sp_xhci:       byte "xhci", 0
.s_sp_intel:      byte "intel", 0
.s_sp_realtek:    byte "realtek", 0
.s_sp_gicv3:      byte "gicv3", 0
.s_sp_apic:       byte "apic", 0
.s_sp_pl011:      byte "pl011", 0
.s_sp_16550:      byte "16550", 0

.s_pcie_vid_did:  byte "VENDOR_DEVICE_ID", 0
.s_pcie_cmd_sts:  byte "COMMAND_STATUS", 0
.s_pcie_class_rev: byte "CLASS_REV", 0
.s_pcie_hdr_type: byte "CACHE_HDR_TYPE", 0
.s_pcie_bar0:     byte "BAR0", 0
.s_pcie_bar1:     byte "BAR1", 0
.s_pcie_cap_ptr:  byte "CAP_PTR", 0
.s_pcie_int_line: byte "INT_LINE_PIN", 0
.s_pcie_msix_ctrl: byte "MSIX_MSG_CTRL", 0
.s_pcie_msix_tbl: byte "MSIX_TABLE_OFF", 0
.s_pcie_msix_pba: byte "MSIX_PBA_OFF", 0

.s_vio_magic:     byte "MAGIC_VALUE", 0
.s_vio_ver:       byte "VERSION", 0
.s_vio_devid:     byte "DEVICE_ID", 0
.s_vio_venid:     byte "VENDOR_ID", 0
.s_vio_devfeat:   byte "DEVICE_FEATURES", 0
.s_vio_drvfeat:   byte "DRIVER_FEATURES", 0
.s_vio_qsel:      byte "QUEUE_SEL", 0
.s_vio_qnum_max:  byte "QUEUE_NUM_MAX", 0
.s_vio_qnum:      byte "QUEUE_NUM", 0
.s_vio_qready:    byte "QUEUE_READY", 0
.s_vio_qnotify:   byte "QUEUE_NOTIFY", 0
.s_vio_istatus:   byte "INTERRUPT_STATUS", 0
.s_vio_iack:      byte "INTERRUPT_ACK", 0
.s_vio_status:    byte "STATUS", 0
.s_vio_qdesc_lo:  byte "QUEUE_DESC_LOW", 0
.s_vio_qdrv_lo:   byte "QUEUE_DRIVER_LOW", 0
.s_vio_qdev_lo:   byte "QUEUE_DEVICE_LOW", 0

.s_nvme_cap:      byte "CAP", 0
.s_nvme_vs:       byte "VS", 0
.s_nvme_intms:    byte "INTMS", 0
.s_nvme_intmc:    byte "INTMC", 0
.s_nvme_cc:       byte "CC", 0
.s_nvme_csts:     byte "CSTS", 0
.s_nvme_aqa:      byte "AQA", 0
.s_nvme_asq:      byte "ASQ", 0
.s_nvme_acq:      byte "ACQ", 0

.s_xhci_caplen:   byte "CAPLENGTH", 0
.s_xhci_hcs1:     byte "HCSPARAMS1", 0
.s_xhci_hcc1:     byte "HCCPARAMS1", 0
.s_xhci_usbcmd:   byte "USBCMD", 0
.s_xhci_usbsts:   byte "USBSTS", 0
.s_xhci_crcr:     byte "CRCR", 0
.s_xhci_dcbaap:   byte "DCBAAP", 0
.s_xhci_config:   byte "CONFIG", 0
.s_xhci_portsc:   byte "PORTSC", 0

.s_intel_ctrl:    byte "CTRL", 0
.s_intel_status:  byte "STATUS", 0
.s_intel_icr:     byte "ICR", 0
.s_intel_ims:     byte "IMS", 0
.s_intel_rctl:    byte "RCTL", 0
.s_intel_tctl:    byte "TCTL", 0
.s_intel_rdt:     byte "RDT", 0
.s_intel_tdt:     byte "TDT", 0

.s_rtk_chipcmd:   byte "ChipCmd", 0
.s_rtk_imr:       byte "IntrMask", 0
.s_rtk_isr:       byte "IntrStatus", 0
.s_rtk_txcfg:     byte "TxConfig", 0
.s_rtk_rxcfg:     byte "RxConfig", 0
.s_rtk_physts:    byte "PHYstatus", 0

.s_gicd_ctlr:     byte "GICD_CTLR", 0
.s_gicd_typer:    byte "GICD_TYPER", 0
.s_gicr_waker:    byte "GICR_WAKER", 0

.s_hpet_gcap:     byte "HPET_GCAP_ID", 0
.s_hpet_gconf:    byte "HPET_GEN_CONF", 0
.s_apic_id:       byte "X2APIC_ID", 0
.s_apic_ver:      byte "X2APIC_VER", 0
.s_apic_tpr:      byte "X2APIC_TPR", 0
.s_apic_eoi:      byte "X2APIC_EOI", 0
.s_hpet_main:     byte "HPET_MAIN_CNT", 0
.s_apic_lvt_tmr:  byte "X2APIC_LVT_TIMER", 0
.s_ioapic_sel:    byte "IOAPIC_IOREGSEL", 0
.s_ioapic_win:    byte "IOAPIC_IOWIN", 0

.s_pl011_dr:      byte "UARTDR", 0
.s_pl011_fr:      byte "UARTFR", 0
.s_pl011_ibrd:    byte "UARTIBRD", 0
.s_pl011_lcrh:    byte "UARTLCR_H", 0
.s_pl011_cr:      byte "UARTCR", 0
.s_pl011_imsc:    byte "UARTIMSC", 0
.s_pl011_icr:     byte "UARTICR", 0

.s_u16550_rbr:    byte "RBR_THR", 0
.s_u16550_ier:    byte "IER", 0
.s_u16550_iir:    byte "IIR_FCR", 0
.s_u16550_lcr:    byte "LCR", 0
.s_u16550_mcr:    byte "MCR", 0
.s_u16550_lsr:    byte "LSR", 0

.s_fld_io_en:     byte "IO_EN", 0
.s_fld_mem_en:    byte "MEM_EN", 0
.s_fld_bm:        byte "BUS_MASTER", 0
.s_fld_intx_dis:  byte "INTX_DIS", 0
.s_fld_cap_list:  byte "CAP_LIST", 0
.s_fld_tbl_sz:    byte "TABLE_SIZE", 0
.s_fld_fmask:     byte "FUNC_MASK", 0
.s_fld_enable:    byte "ENABLE", 0
.s_fld_ack:       byte "ACK", 0
.s_fld_drv:       byte "DRIVER", 0
.s_fld_drv_ok:    byte "DRIVER_OK", 0
.s_fld_feat_ok:   byte "FEATURES_OK", 0
.s_fld_failed:    byte "FAILED", 0
.s_fld_mqes:      byte "MQES", 0
.s_fld_cqr:       byte "CQR", 0
.s_fld_to:        byte "TO", 0
.s_fld_dstrd:     byte "DSTRD", 0
.s_fld_ter:       byte "TER", 0
.s_fld_mnr:       byte "MNR", 0
.s_fld_mjr:       byte "MJR", 0
.s_fld_en:        byte "EN", 0
.s_fld_mps:       byte "MPS", 0
.s_fld_shn:       byte "SHN", 0
.s_fld_iosqes:    byte "IOSQES", 0
.s_fld_iocqes:    byte "IOCQES", 0
.s_fld_rdy:       byte "RDY", 0
.s_fld_cfs:       byte "CFS", 0
.s_fld_shst:      byte "SHST", 0
.s_fld_asqs:      byte "ASQS", 0
.s_fld_acqs:      byte "ACQS", 0
.s_fld_hciver:    byte "HCIVERSION", 0
.s_fld_maxslots:  byte "MAX_SLOTS", 0
.s_fld_maxintrs:  byte "MAX_INTRS", 0
.s_fld_maxports:  byte "MAX_PORTS", 0
.s_fld_rs:        byte "RS", 0
.s_fld_hcrst:     byte "HCRST", 0
.s_fld_inte:      byte "INTE", 0
.s_fld_hsee:      byte "HSEE", 0
.s_fld_hch:       byte "HCH", 0
.s_fld_hse:       byte "HSE", 0
.s_fld_eint:      byte "EINT", 0
.s_fld_cnr:       byte "CNR", 0
.s_fld_ccs:       byte "CCS", 0
.s_fld_ped:       byte "PED", 0
.s_fld_pr:        byte "PR", 0
.s_fld_pls:       byte "PLS", 0
.s_fld_speed:     byte "SPEED", 0
.s_fld_fd:        byte "FD", 0
.s_fld_slu:       byte "SLU", 0
.s_fld_rst:       byte "RST", 0
.s_fld_lu:        byte "LU", 0
.s_fld_tx_en:     byte "TX_EN", 0
.s_fld_rx_en:     byte "RX_EN", 0
.s_fld_link:      byte "LINK_STS", 0
.s_fld_s100:      byte "SPEED_100", 0
.s_fld_s1000:     byte "SPEED_1000", 0
.s_fld_en_g0:     byte "ENABLE_GRP0", 0
.s_fld_en_g1ns:   byte "ENABLE_GRP1NS", 0
.s_fld_are_ns:    byte "ARE_NS", 0
.s_fld_rwp:       byte "RWP", 0
.s_fld_itlines:   byte "IT_LINES", 0
.s_fld_secext:    byte "SECURITY_EXTN", 0
.s_fld_psleep:    byte "PROCESSOR_SLEEP", 0
.s_fld_casleep:   byte "CHILDREN_ASLEEP", 0
.s_fld_busy:      byte "BUSY", 0
.s_fld_rxfe:      byte "RXFE", 0
.s_fld_txff:      byte "TXFF", 0
.s_fld_rxff:      byte "RXFF", 0
.s_fld_txfe:      byte "TXFE", 0
.s_fld_dr:        byte "DR", 0
.s_fld_oe:        byte "OE", 0
.s_fld_thre:      byte "THRE", 0
.s_fld_temt:      byte "TEMT", 0
.sec_str_end:
	align 8
image_end:

end
