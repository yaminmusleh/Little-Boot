#include "symbols.hpp"

namespace lb::symbols
{
    namespace
    {
        struct Header { std::uint32_t magic, count, entries_off, strings_off; };
        struct Entry  { std::uint32_t address, name_off; };

        const Header* g_header = nullptr;
        const Entry*  g_entries = nullptr;
        const char*   g_strings = nullptr;

        constexpr std::uint32_t kMaxDistance = 0x2000;   // 8 KB: bigger than any function here
    }

    bool init(std::uint32_t table_addr)
    {
        const auto* h = reinterpret_cast<const Header*>(table_addr);
        if (h->magic != kMagic || h->count == 0 || h->count > 65536)
        {
            g_header = nullptr;
            return false;
        }
        g_header  = h;
        g_entries = reinterpret_cast<const Entry*>(table_addr + h->entries_off);
        g_strings = reinterpret_cast<const char*>(table_addr + h->strings_off);
        return true;
    }

    std::uint32_t count() { return g_header ? g_header->count : 0; }

    const char* lookup(std::uint32_t addr, std::uint32_t& offset)
    {
        if (!g_header)
            return nullptr;

        // Binary search: last entry with address <= addr.
        std::uint32_t lo = 0, hi = g_header->count;     // [lo, hi)
        while (lo < hi)
        {
            std::uint32_t mid = lo + (hi - lo) / 2;
            if (g_entries[mid].address <= addr)
                lo = mid + 1;
            else
                hi = mid;
        }
        if (lo == 0)
            return nullptr;

        const Entry& e = g_entries[lo - 1];
        offset = addr - e.address;
        if (offset > kMaxDistance)
            return nullptr;
        return g_strings + e.name_off;
    }
}
