// tools/defogger/stub/board/pl011.asm — AArch64 QEMU virt PL011 polled UART driver (0x09000000)
// Dependencies: none
// Regions: text

PL011_BASE  = 0x09000000
PL011_DR    = 0x00              // Data Register
PL011_FR    = 0x18              // Flag Register (bit 4 = RXFE, bit 5 = TXFF)
PL011_IBRD  = 0x24              // Integer Baud Rate Divisor
PL011_FBRD  = 0x28              // Fractional Baud Rate Divisor
PL011_LCR_H = 0x2C              // Line Control
PL011_CR    = 0x30              // Control Register
PL011_IFLS  = 0x34              // Interrupt FIFO Level Select
PL011_IMSC  = 0x38              // Interrupt Mask Set/Clear
PL011_ICR   = 0x44              // Interrupt Clear

if_arch aarch64
    contract init
        inputs    none
        outputs   none
        clobbers  x0, x1, flags
        stack_max 0
        stack_net 0
    end
    contract putc
        inputs    x0
        outputs   none
        clobbers  x1, x2, flags
        stack_max 0
        stack_net 0
    end
    contract rx_ready
        inputs    none
        outputs   x0
        clobbers  x1, flags
        stack_max 0
        stack_net 0
    end
    contract getc
        inputs    none
        outputs   x0
        clobbers  x1, x2, flags
        stack_max 0
        stack_net 0
    end
    contract irq_enable
        inputs    none
        outputs   none
        clobbers  x0, x1, flags
        stack_max 0
        stack_net 0
    end
    contract irq_disable
        inputs    none
        outputs   none
        clobbers  x0, x1, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    // init() -> configure PL011 at 0x09000000 for 115200 8N1, polled
    init:
        movz x0, #0x0900, lsl #16
        str wzr, [x0, #PL011_CR]        // disable UART
        mov w1, #0x7FF
        str w1, [x0, #PL011_ICR]        // clear interrupts
        str wzr, [x0, #PL011_IMSC]      // mask all interrupts
        mov w1, #13
        str w1, [x0, #PL011_IBRD]       // 24 MHz / (16 * 115200) = 13.02
        mov w1, #1
        str w1, [x0, #PL011_FBRD]
        mov w1, #0x70                   // 8N1 + FEN
        str w1, [x0, #PL011_LCR_H]
        str wzr, [x0, #PL011_IFLS]      // RX FIFO trigger at 1/8 full (2 bytes)
        mov w1, #0x301                  // UARTEN | TXE | RXE
        str w1, [x0, #PL011_CR]
        dsb sy
        ret

    // putc(ch=w0) -> transmit one byte, blocking until !TXFF
    putc:
        movz x1, #0x0900, lsl #16
    .wait:
        ldr w2, [x1, #PL011_FR]
        tst w2, #0x20                   // TXFF bit 5
        b.ne .wait
        and w2, w0, #0xFF
        str w2, [x1, #PL011_DR]
        ret

    // rx_ready() -> w0 = 1 if RX byte available (!RXFE), 0 otherwise
    rx_ready:
        movz x1, #0x0900, lsl #16
        ldr w0, [x1, #PL011_FR]
        tst w0, #0x10                   // RXFE bit 4
        cset w0, eq
        ret

    // getc() -> w0 = received byte (0..255), blocking
    getc:
        movz x1, #0x0900, lsl #16
    .wait:
        ldr w2, [x1, #PL011_FR]
        tst w2, #0x10                   // RXFE bit 4
        b.ne .wait
        ldr w0, [x1, #PL011_DR]
        and w0, w0, #0xFF
        ret

    // irq_enable() -> enable PL011 RX & RX-timeout interrupts (RXIM|RTIM = 0x50)
    irq_enable:
        movz x0, #0x0900, lsl #16
        mov  w1, #0x7FF
        str  w1, [x0, #PL011_ICR]
        mov  w1, #0x50
        str  w1, [x0, #PL011_IMSC]
        dsb  sy
        ret

    // irq_disable() -> mask PL011 interrupts
    irq_disable:
        movz x0, #0x0900, lsl #16
        str  wzr, [x0, #PL011_IMSC]
        dsb  sy
        ret
end
end
