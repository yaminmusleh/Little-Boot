#pragma once

#include <cstddef>
#include <cstdint>

namespace lb
{
    // Fixed-size line buffer with just enough formatting for a kernel:
    // strings, characters, hex and decimal.  No heap, no libc, never overflows.
    template <std::size_t N>
    class LineBuf
    {
    public:
        LineBuf() { buf_[0] = '\0'; }

        LineBuf& ch(char c)
        {
            if (len_ + 1 < N)
            {
                buf_[len_++] = c;
                buf_[len_] = '\0';
            }
            return *this;
        }

        LineBuf& str(const char* s)
        {
            while (s && *s)
                ch(*s++);
            return *this;
        }

        // Lowest `digits` hex digits of `v`, upper case, no prefix.
        LineBuf& hex(std::uint32_t v, int digits = 8)
        {
            for (int i = digits - 1; i >= 0; --i)
                ch("0123456789ABCDEF"[(v >> (i * 4)) & 0xF]);
            return *this;
        }

        // Hex with no leading zeros ("0" for zero), for offsets like +0x2F.
        LineBuf& hex_min(std::uint32_t v)
        {
            int digits = 1;
            while (digits < 8 && (v >> (digits * 4)))
                ++digits;
            return hex(v, digits);
        }

        LineBuf& dec(std::uint32_t v)
        {
            char tmp[10];
            int n = 0;
            do { tmp[n++] = static_cast<char>('0' + v % 10); v /= 10; } while (v);
            while (n) ch(tmp[--n]);
            return *this;
        }

        // Pad with spaces until the line is `col` characters long.
        LineBuf& pad(std::size_t col)
        {
            while (len_ < col && len_ + 1 < N)
                ch(' ');
            return *this;
        }

        void clear() { len_ = 0; buf_[0] = '\0'; }
        std::size_t size() const { return len_; }
        const char* c_str() const { return buf_; }

    private:
        char buf_[N];
        std::size_t len_ = 0;
    };
}
