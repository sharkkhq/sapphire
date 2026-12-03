// tools/defogger/stub/x86_64/boot.asm — BIOS 16-bit real -> 32-bit protected -> 64-bit long mode bootstrap
// Loaded by SeaBIOS at 0x7C00. Uses INT 0x13 AH=0x42 (EDD LBA read) to load the rest of the
// image (up to 63 sectors = 31.5 KiB) to 0x7E00, sets up PAE 2 MiB identity paging for
// 0x00000000..0x01FFFFFF (32 MiB, leaving >= 0x02000000 unmapped for #PF fault-safe tests),
// and enters 64-bit long mode at lm64_entry, which jumps to stub_entry64.
//
// Dependencies: none (included at org 0x7C00 by image root file)

// ---- 16-bit Real Mode Boot Sector (512 bytes at 0x7C00) ----
bits 16

boot_start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    cld
    mov byte [boot_drive], dl

    // Load 63 sectors from LBA 1 into 0x0000:0x7E00 via INT 13h AH=42h
    mov si, boot_dap
    mov ah, 0x42
    mov dl, byte [boot_drive]
    int 0x13
    jc .disk_err

    // Enable A20 via Fast A20 gate (port 0x92)
    in al, 0x92
    or al, 0x02
    and al, 0xFE                // never assert fast reset bit 0
    out 0x92, al

    // Load GDT and enter 32-bit protected mode
    lgdt [gdt_desc]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp 0x08:pm32_entry

.disk_err:
    hlt
    jmp .disk_err

boot_drive:
    byte 0

align 4
boot_dap:
    byte 16                     // DAP size
    byte 0                      // reserved
    word 80                     // sector count (80 * 512 = 40,960 bytes)
    word 0x7E00                 // destination offset
    word 0x0000                 // destination segment
    qword 1                     // starting LBA = 1

align 8
gdt_table:
    qword 0x0000000000000000    // 0x00: null
    qword 0x00CF9A000000FFFF    // 0x08: 32-bit code (base=0, limit=4G, RX)
    qword 0x00CF92000000FFFF    // 0x10: 32-bit data (base=0, limit=4G, RW)
    qword 0x00AF9A000000FFFF    // 0x18: 64-bit code (L=1, D=0, RX)
    qword 0x00CF92000000FFFF    // 0x20: 64-bit data (RW)
gdt_end:

gdt_desc:
    word gdt_end - gdt_table - 1
    dword gdt_table

padto 510
word 0xAA55

// ---- Sector 1 (0x7E00): 32-bit Protected Mode -> 64-bit Long Mode ----
bits 32

pm32_entry:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x7C00

    // Zero PAE page tables at 0x20000..0x23FFF (16 KiB = 4096 dwords)
    mov edi, 0x20000
    xor eax, eax
    mov ecx, 4096
    rep stosd

    // PML4[0] -> PDPT at 0x21000
    mov dword [0x20000], 0x21003
    // PDPT[0] -> PD at 0x22000 (0x00000000..0x3FFFFFFF)
    mov dword [0x21000], 0x22003
    // PDPT[3] -> PD_hi at 0x23000 (0xC0000000..0xFFFFFFFF, for LAPIC at 0xFEE00000)
    mov dword [0x21018], 0x23003
    // PD[0..15] -> 16 x 2 MiB identity-mapped pages (0x00000000..0x01FFFFFF = 32 MiB)
    // Addresses 0x02000000..0xFEDFFFFF (incl. 0x40000000) remain unmapped for #PF fault-safe tests
    mov edi, 0x22000
    mov eax, 0x00000083         // Present | Writable | PS (2 MiB)
    mov ecx, 16
.pt_lp:
    mov dword [edi], eax
    mov dword [edi + 4], 0
    add eax, 0x00200000
    add edi, 8
    dec ecx
    jnz .pt_lp

    // PD_hi[503] -> 2 MiB uncacheable identity map for LAPIC at 0xFEE00000
    // (0xFEE00000 - 0xC0000000) >> 21 = 503; 503 * 8 = 4024 = 0xFB8
    mov dword [0x23FB8], 0xFEE0009B   // Present | Writable | PWT | PCD | PS
    mov dword [0x23FBC], 0

    // Load CR3 = PML4
    mov eax, 0x20000
    mov cr3, eax

    // Enable CR4.PAE (bit 5)
    mov eax, cr4
    or eax, 0x20
    mov cr4, eax

    // Enable IA32_EFER.LME (MSR 0xC0000080, bit 8)
    mov ecx, 0xC0000080
    rdmsr
    or eax, 0x100
    wrmsr

    // Enable CR0.PG (bit 31) | MP (bit 1), clear EM (bit 2)
    mov eax, cr0
    and eax, 0xFFFFFFFB
    or eax, 0x80000002
    mov cr0, eax

    // Far jump to 64-bit long mode code segment 0x18
    jmp 0x18:lm64_entry

bits 64
lm64_entry:
    mov ax, 0x20
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov rsp, 0x60000
    cld
    // Falls through directly into the 64-bit stub entry placed after include "boot.asm"
