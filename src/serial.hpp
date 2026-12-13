#pragma once

#include <cstdint>

namespace lb::serial
{
    // COM1 (0x3F8), 115200 baud, 8N1, polled (no interrupts), so it is safe to
    // use from the panic path with IF = 0.  QEMU: `-serial stdio` or
    // `-serial file:build/serial.log`.
    bool init();                    // false if no UART answers
    bool ready();
    void putc(char c);              // '\n' is sent as "\r\n"
    void puts(const char* s);
}
