#include "backtrace.hpp"
#include "boot_info.hpp"
#include "symbols.hpp"

extern "C" char __kernel_text_start[];
extern "C" char __kernel_text_end[];

namespace lb
{
    namespace
    {
        constexpr std::uint32_t kScanBytes = 8192;     // how much stack to look at
        constexpr std::uint32_t kMaxChain  = 32;

        std::uint8_t byte_at(std::uint32_t a) { return *reinterpret_cast<const std::uint8_t*>(a); }
        std::uint32_t dword_at(std::uint32_t a) { return *reinterpret_cast<const std::uint32_t*>(a); }

        bool stack_range_ok(std::uint32_t lo, std::uint32_t top) { return lo >= 0x1000 && lo < top; }
    }

    bool is_code_address(std::uint32_t addr)
    {
        const BootInfo* bi = g_boot_info;
        if (bi && addr >= bi->stage2_start && addr < bi->stage2_end)
            return true;
        return addr >= reinterpret_cast<std::uint32_t>(__kernel_text_start) &&
               addr <  reinterpret_cast<std::uint32_t>(__kernel_text_end);
    }

    bool preceded_by_call(std::uint32_t ra)
    {
        if (!is_code_address(ra) || !is_code_address(ra - 7))
            return false;

        // call rel32            E8 cd           (5 bytes)  target must be code too
        if (byte_at(ra - 5) == 0xE8)
        {
            std::uint32_t rel = dword_at(ra - 4);
            return is_code_address(ra + rel);
        }
        // call r32              FF D0+r         (2)
        if (byte_at(ra - 2) == 0xFF && (byte_at(ra - 1) & 0xF8) == 0xD0)
            return true;
        // call [r32]            FF 10+r         (2)   r != esp/ebp
        if (byte_at(ra - 2) == 0xFF && (byte_at(ra - 1) & 0xF8) == 0x10 &&
            (byte_at(ra - 1) & 7) != 4 && (byte_at(ra - 1) & 7) != 5)
            return true;
        // call [r32+disp8]      FF 50+r ib      (3)   r != esp
        if (byte_at(ra - 3) == 0xFF && (byte_at(ra - 2) & 0xF8) == 0x50 &&
            (byte_at(ra - 2) & 7) != 4)
            return true;
        // call [esp+disp8]      FF 54 24 ib     (4)   (SIB form, also [reg*s+reg+d8])
        if (byte_at(ra - 4) == 0xFF && byte_at(ra - 3) == 0x54)
            return true;
        // call [abs32] / [r32+disp32]   FF 15 id / FF 90+r id   (6)
        if (byte_at(ra - 6) == 0xFF &&
            (byte_at(ra - 5) == 0x15 ||
             ((byte_at(ra - 5) & 0xF8) == 0x90 && (byte_at(ra - 5) & 7) != 4)))
            return true;
        return false;
    }

    namespace
    {
        void add(Backtrace& bt, std::uint32_t address, std::uint32_t slot, FrameKind kind)
        {
            if (bt.count >= Backtrace::kMax)
            {
                bt.truncated = true;
                return;
            }
            bt.entries[bt.count++] = {address, slot, kind};
        }

        // An IRET frame left on the stack by an interrupt that was taken
        // (EIP, CS = kernel code selector, EFLAGS with the reserved bit set).
        bool looks_like_iret_frame(std::uint32_t slot, std::uint32_t limit)
        {
            if (slot + 12 > limit)
                return false;
            std::uint32_t eip = dword_at(slot), cs = dword_at(slot + 4), fl = dword_at(slot + 8);
            if (!is_code_address(eip) || cs != kKernelCodeSel)
                return false;
            // bit 1 set; bits 3, 5, 15 and 22..31 are reserved-zero in EFLAGS
            return (fl & 0x2) && (fl & 0xFFC08028) == 0;
        }
    }

    void capture_backtrace(const ExceptionFrame& f, Backtrace& out)
    {
        out.count = 0;
        out.truncated = false;
        out.stack_valid = true;

        add(out, f.eip, 0, FrameKind::Pc);

        const std::uint32_t top = g_boot_info ? g_boot_info->stack_top : kMainStackTop;
        const std::uint32_t esp = f.esp & ~3u;
        if (!stack_range_ok(esp, top))
        {
            out.stack_valid = false;
            return;
        }

        // Slots that an EBP chain says hold a return address.
        std::uint32_t chain[kMaxChain];
        std::uint32_t chain_n = 0;
        for (std::uint32_t ebp = f.ebp, i = 0; i < kMaxChain; ++i)
        {
            if ((ebp & 3) || ebp < esp || ebp + 8 > top)
                break;
            chain[chain_n++] = ebp + 4;
            std::uint32_t next = dword_at(ebp);
            if (next <= ebp)
                break;
            ebp = next;
        }

        std::uint32_t limit = esp + kScanBytes;
        if (limit > top || limit < esp)
            limit = top;

        for (std::uint32_t slot = esp; slot + 4 <= limit; slot += 4)
        {
            if (looks_like_iret_frame(slot, limit))
            {
                add(out, dword_at(slot), slot, FrameKind::Interrupt);
                slot += 8;                  // skip CS and EFLAGS
                continue;
            }

            std::uint32_t v = dword_at(slot);
            if (!preceded_by_call(v))
                continue;

            FrameKind kind = FrameKind::Scan;
            for (std::uint32_t i = 0; i < chain_n; ++i)
                if (chain[i] == slot)
                    kind = FrameKind::FramePointer;
            add(out, v, slot, kind);
        }
    }

    const char* symbolize(std::uint32_t addr, bool is_return_address, std::uint32_t& offset)
    {
        if (is_return_address && addr != 0)
        {
            const char* name = symbols::lookup(addr - 1, offset);
            if (name)
                ++offset;               // offset of the return address itself
            return name;
        }
        return symbols::lookup(addr, offset);
    }

    const char* symbolize(const BacktraceEntry& e, std::uint32_t& offset)
    {
        const bool ret = e.kind == FrameKind::FramePointer || e.kind == FrameKind::Scan;
        return symbolize(e.address, ret, offset);
    }

    const char* frame_kind_name(FrameKind k)
    {
        switch (k)
        {
        case FrameKind::Pc:           return "pc";
        case FrameKind::FramePointer: return "fp";
        case FrameKind::Scan:         return "scan";
        case FrameKind::Interrupt:    return "irq";
        }
        return "?";
    }
}
