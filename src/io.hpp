#pragma once

#include <cstdint>

namespace lb
{
    inline void outb(std::uint16_t port, std::uint8_t value)
    {
        asm volatile("outb %0, %1" : : "a"(value), "Nd"(port));
    }

    inline std::uint8_t inb(std::uint16_t port)
    {
        std::uint8_t value;
        asm volatile("inb %1, %0" : "=a"(value) : "Nd"(port));
        return value;
    }

    [[noreturn]] inline void halt_forever()
    {
        for (;;)
            asm volatile("cli; hlt");
    }
}
