#include "serial.hpp"
#include "io.hpp"

namespace lb::serial
{
    namespace
    {
        constexpr std::uint16_t COM1 = 0x3F8;
        // Register offsets from the base port (DLAB = 0 unless noted)
        constexpr std::uint16_t THR = 0;    // transmit holding        (write)
        constexpr std::uint16_t IER = 1;    // interrupt enable
        constexpr std::uint16_t DLL = 0;    // divisor latch low       (DLAB = 1)
        constexpr std::uint16_t DLH = 1;    // divisor latch high      (DLAB = 1)
        constexpr std::uint16_t FCR = 2;    // FIFO control
        constexpr std::uint16_t LCR = 3;    // line control
        constexpr std::uint16_t MCR = 4;    // modem control
        constexpr std::uint16_t LSR = 5;    // line status
        constexpr std::uint8_t  LSR_THR_EMPTY = 0x20;

        bool g_ready = false;
    }

    bool init()
    {
        // A missing UART reads back 0xFF from every register.
        if (inb(COM1 + LSR) == 0xFF)
            return g_ready = false;

        outb(COM1 + IER, 0x00);     // no interrupts: we poll
        outb(COM1 + LCR, 0x80);     // DLAB on
        outb(COM1 + DLL, 0x01);     // divisor 1 = 115200 baud
        outb(COM1 + DLH, 0x00);
        outb(COM1 + LCR, 0x03);     // 8 data bits, no parity, 1 stop bit
        outb(COM1 + FCR, 0xC7);     // enable + clear FIFOs, 14-byte threshold
        outb(COM1 + MCR, 0x0B);     // DTR, RTS, OUT2

        // Loopback self-test: what we send must come back.
        outb(COM1 + MCR, 0x1E);
        outb(COM1 + THR, 0xAE);
        if (inb(COM1 + THR) != 0xAE)
            return g_ready = false;
        outb(COM1 + MCR, 0x0F);     // back to normal operation

        return g_ready = true;
    }

    bool ready() { return g_ready; }

    void putc(char c)
    {
        if (!g_ready)
            return;
        if (c == '\n')
            putc('\r');
        // Bounded wait: never hang the (possibly dying) kernel on a dead UART.
        for (unsigned spin = 0; spin < 200000; ++spin)
            if (inb(COM1 + LSR) & LSR_THR_EMPTY)
                break;
        outb(COM1 + THR, static_cast<std::uint8_t>(c));
    }

    void puts(const char* s)
    {
        while (s && *s)
            putc(*s++);
    }
}
