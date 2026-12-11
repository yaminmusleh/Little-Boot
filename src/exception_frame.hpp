#pragma once

#include <cstddef>
#include <cstdint>

namespace lb
{
    // This namespace contains all the exception frame structures used in the kernel.

    struct ExceptionFrame
    {
        // pushed last by exception_common (lowest addresses)
        std::uint32_t cr4, cr3, cr2, cr0;
        std::uint32_t gs, fs, es, ds, ss; // low 16 bit only, upper zero

        // PUSHAD block (pushed first by exception_common, highest addresses)
        std::uint32_t edi, esi, ebp;
        std::uint32_t esp; // ESP at the time of the exception, not the ESP after the PUSHAD (fixed up by the stub)
        std::uint32_t ebx, edx, ecx, eax;

        // pushed by the stub (lowest addresses)
        std::uint32_t vector; // 0-31, or 0xFFFFFFFF for vectors 48-255

        std::uint32_t error_code; // 0 when the CPU pushes none, or the error code pushed by the CPU (if any)

        // pushed by the CPU (same privelege exception: no ESP/SS)
        std::uint32_t eip, cs, eflags;
    };

    // These must match EXF_* in exceptions.asm.
    
    static_assert(sizeof(ExceptionFrame) == 88);
    static_assert(offsetof(ExceptionFrame, cr4) == 0);
    static_assert(offsetof(ExceptionFrame, cr0) == 12);
    static_assert(offsetof(ExceptionFrame, gs) == 16);
    static_assert(offsetof(ExceptionFrame, ss) == 32);
    static_assert(offsetof(ExceptionFrame, edi) == 36);
    static_assert(offsetof(ExceptionFrame, esp) == 48);
    static_assert(offsetof(ExceptionFrame, eax) == 64);
    static_assert(offsetof(ExceptionFrame, vector) == 68);
    static_assert(offsetof(ExceptionFrame, error_code) == 72);
    static_assert(offsetof(ExceptionFrame, eip) == 76);
    static_assert(offsetof(ExceptionFrame, eflags) == 84);

}