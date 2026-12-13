// Panic page 2: stack dump + backtrace, drawn straight into VGA text memory.
//
// Like the assembly panic screen this never touches the terminal state; the
// fault may have happened inside the terminal code.  Page 1 (registers, flags,
// code bytes) is drawn by exceptions.asm.

#include "backtrace.hpp"
#include "boot_info.hpp"
#include "crash_report.hpp"
#include "fmt.hpp"
#include "symbols.hpp"

namespace lb
{
    namespace
    {
        constexpr int kWidth = 80;
        constexpr int kHeight = 25;

        // Same attributes as the assembly side (terminal.asm / exceptions.asm)
        constexpr std::uint8_t kHeader = 0x4F;   // white on red
        constexpr std::uint8_t kFooter = 0x70;   // black on light grey
        constexpr std::uint8_t kDefault = 0x07;
        constexpr std::uint8_t kDim = 0x08;
        constexpr std::uint8_t kGreen = 0x0A;
        constexpr std::uint8_t kAccent = 0x0B;
        constexpr std::uint8_t kError = 0x0C;
        constexpr std::uint8_t kWarn = 0x0E;
        constexpr std::uint8_t kWhite = 0x0F;

        // Code page 437
        constexpr std::uint8_t kShade1 = 0xB0, kShade2 = 0xB1, kShade3 = 0xB2;
        constexpr std::uint8_t kVLine = 0xB3, kHLine = 0xC4;

        volatile std::uint16_t* const kVga = reinterpret_cast<volatile std::uint16_t*>(0xB8000);

        void put(int row, int col, std::uint8_t ch, std::uint8_t attr)
        {
            if (row < 0 || row >= kHeight || col < 0 || col >= kWidth)
                return;
            kVga[row * kWidth + col] = static_cast<std::uint16_t>((attr << 8) | ch);
        }

        // Returns the column after the last character written (clips at col 80).
        int text(int row, int col, const char* s, std::uint8_t attr)
        {
            while (s && *s)
                put(row, col++, static_cast<std::uint8_t>(*s++), attr);
            return col;
        }

        void fill_row(int row, std::uint8_t ch, std::uint8_t attr)
        {
            for (int c = 0; c < kWidth; ++c)
                put(row, c, ch, attr);
        }

        void clear_screen()
        {
            for (int i = 0; i < kWidth * kHeight; ++i)
                kVga[i] = 0x0720;
        }

        void divider(int row, const char* title, std::uint8_t title_attr = kAccent)
        {
            fill_row(row, kHLine, kDim);
            put(row, 1, ' ', kDim);
            int c = text(row, 2, title, title_attr);
            put(row, c, ' ', kDim);
        }

        std::uint8_t hex_attr(std::uint32_t v, std::uint32_t esp, std::uint32_t top)
        {
            if (v == 0)
                return kDim;
            if (preceded_by_call(v))
                return kGreen;          // looks like a return address
            if (is_code_address(v))
                return kWarn;           // points into code, but not after a CALL
            if (v >= esp && v <= top)
                return kAccent;         // points into the stack
            return kWhite;
        }

        void draw_chrome(const ExceptionFrame& f)
        {
            clear_screen();

            // Header: same look as page 1
            fill_row(0, ' ', kHeader);
            put(0, 1, ' ', kHeader);
            put(0, 2, kShade1, kHeader);
            put(0, 3, kShade2, kHeader);
            put(0, 4, kShade3, kHeader);
            int c = text(0, 6, "KERNEL PANIC", kHeader);
            put(0, c + 1, kShade3, kHeader);
            put(0, c + 2, kShade2, kHeader);
            put(0, c + 3, kShade1, kHeader);
            put(0, c + 5, kVLine, kHeader);
            c = text(0, c + 7, exception_name(f.vector), kHeader);
            LineBuf<64> v;
            v.str("  vector ");
            if (f.vector < 32) v.dec(f.vector); else v.str("??");
            text(0, c, v.c_str(), kHeader);

            // Footer
            fill_row(kHeight - 1, ' ', kFooter);
            c = text(kHeight - 1, 1, " R ", kFooter);
            put(kHeight - 1, c, kVLine, kFooter);
            c = text(kHeight - 1, c + 1, " TAB/1 registers ", kFooter);
            put(kHeight - 1, c, kVLine, kFooter);
            c = text(kHeight - 1, c + 1, " reboot ", kFooter);
            put(kHeight - 1, c, kVLine, kFooter);
            text(kHeight - 1, c + 1, " page 2/2 ", kFooter);
        }

        void draw_stack(const ExceptionFrame& f, bool stack_valid, std::uint32_t top)
        {
            LineBuf<128> t;
            t.str("STACK DUMP   ESP = ").hex(f.esp);
            divider(2, t.c_str());

            if (!stack_valid)
            {
                text(3, 2, "ESP is outside the kernel stack: nothing to show.", kError);
                return;
            }

            std::uint32_t addr = f.esp & ~3u;
            for (int row = 0; row < 8; ++row, addr += 16)
            {
                const int r = 3 + row;
                LineBuf<16> a;
                a.hex(addr).str(": ");
                int c = text(r, 2, a.c_str(), kDim);

                std::uint32_t first_code = 0;
                for (int i = 0; i < 4; ++i)
                {
                    const std::uint32_t v = *reinterpret_cast<const std::uint32_t*>(addr + 4 * i);
                    LineBuf<16> w;
                    w.hex(v);
                    c = text(r, c, w.c_str(), hex_attr(v, f.esp, top)) + 1;
                    if (!first_code && is_code_address(v))
                        first_code = v;
                }

                if (first_code)
                {
                    std::uint32_t off = 0;
                    const char* name = symbolize(first_code, preceded_by_call(first_code), off);
                    if (name)
                    {
                        LineBuf<64> s;
                        s.str(name).str("+0x").hex_min(off);
                        text(r, 51, s.c_str(), kDim);
                    }
                }
            }

            text(11, 2, "green = return address   yellow = code pointer   cyan = stack pointer", kDim);
        }

        void draw_backtrace(const Backtrace& bt)
        {
            divider(13, "BACKTRACE");

            constexpr int kFirstRow = 14;
            constexpr int kRows = 10;
            std::size_t shown = bt.count < kRows ? bt.count : kRows;

            for (std::size_t i = 0; i < shown; ++i)
            {
                const int r = kFirstRow + static_cast<int>(i);
                const BacktraceEntry& e = bt.entries[i];

                LineBuf<16> n;
                n.ch('#').dec(static_cast<std::uint32_t>(i));
                text(r, 2, n.c_str(), kAccent);

                LineBuf<16> a;
                a.hex(e.address);
                text(r, 7, a.c_str(), e.kind == FrameKind::Pc ? kError : kWhite);

                std::uint32_t off = 0;
                const char* name = symbolize(e, off);
                if (name)
                {
                    LineBuf<96> s;
                    s.str(name).str("+0x").hex_min(off);
                    text(r, 18, s.c_str(), kDefault);
                }
                else
                    text(r, 18, "(no symbol)", kDim);

                LineBuf<16> k;
                k.ch('[').str(frame_kind_name(e.kind)).ch(']');
                text(r, 70, k.c_str(), e.kind == FrameKind::FramePointer || e.kind == FrameKind::Pc ? kGreen : kWarn);
            }

            if (bt.count > shown || bt.truncated)
            {
                LineBuf<64> m;
                m.str("... ").dec(static_cast<std::uint32_t>(bt.count - shown)).str("+ more frames in the serial log");
                text(kFirstRow + kRows, 2, m.c_str(), kDim);
            }
            else if (!bt.stack_valid)
                text(kFirstRow + 1, 2, "stack unavailable: only the faulting EIP is known", kWarn);
        }
    }
}

extern "C" void kernel_panic_page(const lb::ExceptionFrame* frame)
{
    using namespace lb;
    if (!frame)
        return;
    const std::uint32_t top = g_boot_info ? g_boot_info->stack_top : kMainStackTop;

    Backtrace bt;
    capture_backtrace(*frame, bt);

    draw_chrome(*frame);
    draw_stack(*frame, bt.stack_valid, top);
    draw_backtrace(bt);
}

// Page 1, row 21: "TRACE  crash_deep_c+0x0 < crash_deep_b+0x5 < ..." clipped to the row.
extern "C" void kernel_trace_strip(const lb::ExceptionFrame* frame)
{
    using namespace lb;
    constexpr int kRow = 21;
    constexpr int kLastCol = 78;

    if (!frame)
        return;
    for (int c = 0; c < kWidth; ++c)                // clear the row first
        put(kRow, c, ' ', kDefault);

    Backtrace bt;
    capture_backtrace(*frame, bt);

    int col = text(kRow, 2, "TRACE ", kAccent);
    for (std::size_t i = 0; i < bt.count; ++i)
    {
        std::uint32_t off = 0;
        const char* name = symbolize(bt.entries[i], off);

        if (name && name[0] == 'l' && name[1] == 'b' && name[2] == ':' && name[3] == ':')
            name += 4;                              // drop the namespace to save width

        LineBuf<96> s;
        if (i)
            s.str(" < ");
        if (!name)
            s.hex(bt.entries[i].address);
        else if (i == 0)
            s.str(name).str("+0x").hex_min(off);    // exact position only for the faulting pc
        else
            s.str(name);

        if (col + static_cast<int>(s.size()) > kLastCol - 3)
        {
            text(kRow, col, " ...", kDim);
            return;
        }
        col = text(kRow, col, s.c_str(), i == 0 ? kError : kWhite);
    }
}
