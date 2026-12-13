#pragma once

#include <cstdint>

#include "exception_frame.hpp"
#include "fmt.hpp"

namespace lb
{
    // Vectors that make the CPU push an error code (same mask as
    // EX_ERRCODE_MASK in exceptions.asm).
    constexpr std::uint32_t kErrorCodeMask =
        (1u << 8) | (1u << 10) | (1u << 11) | (1u << 12) | (1u << 13) |
        (1u << 14) | (1u << 17) | (1u << 21) | (1u << 29) | (1u << 30);

    // "#GP General Protection Fault", or "INT  Unexpected Interrupt" for the
    // 0xFFFFFFFF vector used by unhandled vectors 48-255.
    const char* exception_name(std::uint32_t vector);

    inline bool has_error_code(std::uint32_t vector)
    {
        return vector < 32 && ((kErrorCodeMask >> vector) & 1);
    }

    // Append "CF ZF IF ..." (the set bits of EFLAGS) to `out`.
    void append_eflags_names(LineBuf<128>& out, std::uint32_t eflags);

    // One-line decoding of the error code for #TS/#NP/#SS/#GP, or of the page
    // fault cause for #PF.  Appends nothing if there is nothing to say.
    void append_error_decoding(LineBuf<128>& out, const ExceptionFrame& f);
}

// Called from the assembly panic path (cdecl): dump everything to COM1.
extern "C" void kernel_crash_report(const lb::ExceptionFrame* frame);

// Called from the assembly panic path (cdecl): draw panic page 2
// (stack dump + backtrace) straight to VGA.
extern "C" void kernel_panic_page(const lb::ExceptionFrame* frame);

// Called from the assembly panic path (cdecl) at the end of page 1: draws a
// one-line call trace (row 21) from the same backtrace as page 2.
extern "C" void kernel_trace_strip(const lb::ExceptionFrame* frame);
