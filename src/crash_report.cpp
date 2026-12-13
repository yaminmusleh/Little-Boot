#include "crash_report.hpp"

#include "backtrace.hpp"
#include "boot_info.hpp"
#include "serial.hpp"
#include "symbols.hpp"

namespace lb
{
    namespace
    {
        const char* const kNames[33] = {
            "#DE  Divide Error",
            "#DB  Debug",
            "NMI  Non-Maskable Interrupt",
            "#BP  Breakpoint",
            "#OF  Overflow",
            "#BR  BOUND Range Exceeded",
            "#UD  Invalid Opcode",
            "#NM  Device Not Available",
            "#DF  Double Fault",
            "---  Coprocessor Segment Overrun",
            "#TS  Invalid TSS",
            "#NP  Segment Not Present",
            "#SS  Stack-Segment Fault",
            "#GP  General Protection Fault",
            "#PF  Page Fault",
            "---  Reserved",
            "#MF  x87 Floating-Point Error",
            "#AC  Alignment Check",
            "#MC  Machine Check",
            "#XM  SIMD Floating-Point Exception",
            "#VE  Virtualization Exception",
            "#CP  Control Protection",
            "---  Reserved", "---  Reserved", "---  Reserved", "---  Reserved",
            "---  Reserved", "---  Reserved",
            "#HV  Hypervisor Injection",
            "#VC  VMM Communication",
            "#SX  Security Exception",
            "---  Reserved",
            "INT  Unexpected Interrupt",
        };

        struct FlagName { std::uint8_t bit; const char* name; };
        constexpr FlagName kFlags[] = {
            {0, "CF"}, {2, "PF"}, {4, "AF"}, {6, "ZF"}, {7, "SF"}, {8, "TF"}, {9, "IF"},
            {10, "DF"}, {11, "OF"}, {14, "NT"}, {16, "RF"}, {17, "VM"}, {18, "AC"}, {21, "ID"},
        };

        void emit(LineBuf<128>& line)
        {
            serial::puts(line.c_str());
            serial::putc('\n');
            line.clear();
        }

        void rule(const char* title)
        {
            LineBuf<128> l;
            l.str("---- ").str(title).ch(' ');
            while (l.size() < 72)
                l.ch('-');
            emit(l);
        }

        // "name+0xOFF" or "?" into `l`. Words that follow a CALL are resolved as
        // return addresses (see symbolize()).
        void append_symbol(LineBuf<128>& l, std::uint32_t addr, bool as_return = false)
        {
            std::uint32_t off = 0;
            const char* name = symbolize(addr, as_return, off);
            if (!name)
            {
                l.ch('?');
                return;
            }
            l.str(name).str("+0x").hex_min(off);
        }
    }

    const char* exception_name(std::uint32_t vector)
    {
        return kNames[vector < 32 ? vector : 32];
    }

    void append_eflags_names(LineBuf<128>& out, std::uint32_t eflags)
    {
        bool first = true;
        for (const FlagName& f : kFlags)
        {
            if (!((eflags >> f.bit) & 1))
                continue;
            if (!first)
                out.ch(' ');
            out.str(f.name);
            first = false;
        }
    }

    void append_error_decoding(LineBuf<128>& out, const ExceptionFrame& f)
    {
        const std::uint32_t e = f.error_code;
        if (f.vector >= 10 && f.vector <= 13)
        {
            if (e == 0)
            {
                out.str("no selector involved (privileged op, bad operand, null selector)");
                return;
            }
            out.str("selector index ").dec((e >> 3) & 0x1FFF).str(" in ");
            out.str((e & 2) ? "IDT" : (e & 4) ? "LDT" : "GDT");
            out.str(" (selector 0x").hex(e & 0xFFFC, 4).ch(')');
            if (e & 1)
                out.str(", external event");
        }
        else if (f.vector == 14)
        {
            out.str((e & 1) ? "protection violation" : "page not present");
            out.str((e & 2) ? " on write" : " on read");
            out.str((e & 4) ? " in user mode" : " in supervisor mode");
            if (e & 8)  out.str(", reserved bit set");
            if (e & 16) out.str(", instruction fetch");
            out.str(", CR2=0x").hex(f.cr2);
        }
    }
}

extern "C" void kernel_crash_report(const lb::ExceptionFrame* frame)
{
    using namespace lb;
    if (!serial::ready() || !frame)
        return;
    const ExceptionFrame& f = *frame;
    LineBuf<128> l;

    serial::puts("\n");
    l.str("=== KERNEL PANIC ");
    while (l.size() < 72) l.ch('=');
    emit(l);

    l.str(exception_name(f.vector)).str("   vector ");
    if (f.vector < 32) l.dec(f.vector); else l.str("?? (48-255)");
    if (has_error_code(f.vector))
        l.str("   error code 0x").hex(f.error_code);
    emit(l);

    append_error_decoding(l, f);
    if (l.size()) emit(l);

    if (f.vector == 8)
    {
        l.str("double fault via task gate: registers are the state saved in the interrupted task's TSS");
        emit(l);
    }

    rule("registers");
    l.str("EAX=").hex(f.eax).str("  EBX=").hex(f.ebx).str("  ECX=").hex(f.ecx).str("  EDX=").hex(f.edx);
    emit(l);
    l.str("ESI=").hex(f.esi).str("  EDI=").hex(f.edi).str("  EBP=").hex(f.ebp).str("  ESP=").hex(f.esp);
    emit(l);
    l.str("EIP=").hex(f.eip).str("  <");
    append_symbol(l, f.eip);
    l.str(">  EFLAGS=").hex(f.eflags).str(" [");
    append_eflags_names(l, f.eflags);
    l.str("] IOPL=").dec((f.eflags >> 12) & 3);
    emit(l);
    l.str("CS=").hex(f.cs, 4).str(" SS=").hex(f.ss, 4).str(" DS=").hex(f.ds, 4)
     .str(" ES=").hex(f.es, 4).str(" FS=").hex(f.fs, 4).str(" GS=").hex(f.gs, 4);
    emit(l);
    l.str("CR0=").hex(f.cr0).str("  CR2=").hex(f.cr2).str("  CR3=").hex(f.cr3).str("  CR4=").hex(f.cr4);
    emit(l);

    if (f.eip <= 0xFFFFFFF0u)
    {
        l.str("code @ EIP:");
        const auto* code = reinterpret_cast<const std::uint8_t*>(f.eip);
        for (int i = 0; i < 16; ++i)
            l.ch(' ').hex(code[i], 2);
        emit(l);
    }

    Backtrace bt;
    capture_backtrace(f, bt);

    if (bt.stack_valid)
    {
        rule("stack (from ESP)");
        std::uint32_t addr = f.esp & ~3u;
        for (int row = 0; row < 12; ++row, addr += 16)
        {
            l.hex(addr).str(":");
            std::uint32_t first_code = 0;
            for (int i = 0; i < 4; ++i)
            {
                std::uint32_t v = *reinterpret_cast<const std::uint32_t*>(addr + 4 * i);
                l.ch(' ').hex(v);
                if (!first_code && is_code_address(v))
                    first_code = v;
            }
            if (first_code)
            {
                l.str("   ");
                append_symbol(l, first_code, preceded_by_call(first_code));
            }
            emit(l);
        }
    }
    else
    {
        l.str("ESP is outside the kernel stack: stack dump and scan skipped");
        emit(l);
    }

    rule("backtrace");
    l.str("pc = faulting instruction, fp = frame-pointer chain, scan = CALL-verified guess, irq = interrupted");
    emit(l);
    for (std::size_t i = 0; i < bt.count; ++i)
    {
        std::uint32_t off = 0;
        const char* name = symbolize(bt.entries[i], off);
        l.ch('#').dec(static_cast<std::uint32_t>(i)).pad(4).hex(bt.entries[i].address).str("  ");
        if (name)
            l.str(name).str("+0x").hex_min(off);
        else
            l.ch('?');
        l.pad(52).ch('[').str(frame_kind_name(bt.entries[i].kind)).ch(']');
        emit(l);
    }
    if (bt.truncated)
    {
        l.str("... more frames not shown");
        emit(l);
    }

    l.str("=== END OF REPORT ");
    while (l.size() < 72) l.ch('=');
    emit(l);
}
