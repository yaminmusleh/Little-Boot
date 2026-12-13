#pragma once

#include <cstddef>
#include <cstdint>

#include "exception_frame.hpp"

namespace lb
{
    enum class FrameKind : std::uint8_t
    {
        Pc,             // the faulting EIP itself (exact)
        FramePointer,   // return address found through the EBP chain (reliable)
        Scan,           // return address found by scanning the stack (heuristic)
        Interrupt,      // EIP of a context interrupted by an IRQ/exception
    };

    struct BacktraceEntry
    {
        std::uint32_t address;  // instruction address (return address for calls)
        std::uint32_t slot;     // stack address it was found at (0 for Pc)
        FrameKind kind;
    };

    struct Backtrace
    {
        static constexpr std::size_t kMax = 24;
        BacktraceEntry entries[kMax];
        std::size_t count = 0;
        bool stack_valid = true;    // false: ESP was outside the kernel stack
        bool truncated = false;     // more frames than kMax
    };

    // Does `addr` lie in the assembly image or the C++ kernel image?
    bool is_code_address(std::uint32_t addr);

    // True if the bytes just before `return_addr` form a CALL instruction.
    bool preceded_by_call(std::uint32_t return_addr);

    // Build a backtrace from the register state captured at the exception.
    //
    // The assembly kernel uses EBP as an ordinary register, so a pure frame
    // pointer walk is useless there.  Instead the stack is scanned from ESP
    // upwards and a word is accepted as a return address only if it points into
    // code AND the bytes before it decode as a CALL.  Words that sit exactly in
    // an EBP chain slot (C++ code, built with -fno-omit-frame-pointer) are
    // marked FramePointer, which is stronger evidence than the scan alone.
    void capture_backtrace(const ExceptionFrame& f, Backtrace& out);

    const char* frame_kind_name(FrameKind k);

    // Name an address for display. A RETURN address points at the instruction
    // after the CALL, which can be the first byte of the next function (a call
    // as the last instruction of a function), so it is resolved through
    // `addr - 1` (the call site) and shown with its real offset.
    // Words found on the stack are treated as return addresses when a CALL
    // precedes them. Returns nullptr if no symbol is close enough.
    const char* symbolize(std::uint32_t addr, bool is_return_address, std::uint32_t& offset);
    const char* symbolize(const BacktraceEntry& e, std::uint32_t& offset);
}
