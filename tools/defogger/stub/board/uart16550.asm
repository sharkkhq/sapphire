// tools/defogger/stub/board/uart16550.asm — x86-64 16550 polled UART driver (COM1 at 0x3F8)
// Dependencies: none
// Regions: text

if_arch x86
    bits 64
end

COM1_BASE = 0x3F8
COM1_THR  = COM1_BASE + 0       // Transmit Holding / Receive Buffer
COM1_IER  = COM1_BASE + 1       // Interrupt Enable
COM1_FCR  = COM1_BASE + 2       // FIFO Control
COM1_LCR  = COM1_BASE + 3       // Line Control
COM1_MCR  = COM1_BASE + 4       // Modem Control
COM1_LSR  = COM1_BASE + 5       // Line Status (bit 0 = DR, bit 5 = THRE)

if_arch x86_64
    contract init
        inputs    none
        outputs   none
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract putc
        inputs    rdi
        outputs   none
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract rx_ready
        inputs    none
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
    contract getc
        inputs    none
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
    contract irq_enable
        inputs    none
        outputs   none
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract irq_disable
        inputs    none
        outputs   none
        clobbers  rax, rdx, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch x86_64
    // init() -> configure COM1 for 115200 8N1, polled (IRQs disabled)
    init:
        mov dx, COM1_IER
        xor al, al
        out dx, al              // disable interrupts
        mov dx, COM1_LCR
        mov al, 0x80
        out dx, al              // DLAB = 1
        mov dx, COM1_THR
        mov al, 0x01            // divisor low = 1 (115200 baud)
        out dx, al
        mov dx, COM1_IER
        xor al, al              // divisor high = 0
        out dx, al
        mov dx, COM1_LCR
        mov al, 0x03            // 8N1, DLAB = 0
        out dx, al
        mov dx, COM1_FCR
        mov al, 0x01            // enable FIFOs (preserve any RX bytes queued during BIOS boot)
        out dx, al
        mov dx, COM1_MCR
        mov al, 0x03            // DTR | RTS
        out dx, al
        ret

    // putc(ch=dil) -> transmit one byte, blocking until THRE
    putc:
        mov dx, COM1_LSR
    .wait:
        in al, dx
        test al, 0x20
        jz .wait
        mov dx, COM1_THR
        mov al, dil
        out dx, al
        ret

    // rx_ready() -> eax = 1 if RX byte available, 0 otherwise
    rx_ready:
        mov dx, COM1_LSR
        in al, dx
        and eax, 1
        ret

    // getc() -> eax = received byte (0..255), blocking
    getc:
        mov dx, COM1_LSR
    .wait:
        in al, dx
        test al, 1
        jz .wait
        mov dx, COM1_THR
        xor eax, eax
        in al, dx
        ret

    // irq_enable() -> enable COM1 RX interrupt (OUT2 in MCR + ERBFI in IER)
    irq_enable:
        mov dx, COM1_MCR
        mov al, 0x0B            // DTR | RTS | OUT2 (gates IRQ4 on PC)
        out dx, al
        mov dx, COM1_IER
        mov al, 0x01            // ERBFI (Received Data Available Interrupt)
        out dx, al
        ret

    // irq_disable() -> mask COM1 interrupts
    irq_disable:
        mov dx, COM1_IER
        xor al, al
        out dx, al
        ret
end
end
