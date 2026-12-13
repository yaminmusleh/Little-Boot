// The few libc symbols the compiler may emit calls to even in freestanding mode.
// Written with `rep` string instructions so GCC cannot turn the loops back into
// calls to themselves.

#include <cstddef>

extern "C"
{
    void* memcpy(void* dst, const void* src, std::size_t n)
    {
        void* ret = dst;
        asm volatile("rep movsb" : "+D"(dst), "+S"(src), "+c"(n) : : "memory");
        return ret;
    }

    void* memmove(void* dst, const void* src, std::size_t n)
    {
        auto* d = static_cast<unsigned char*>(dst);
        auto* s = static_cast<const unsigned char*>(src);
        if (d == s || n == 0)
            return dst;
        if (d < s || d >= s + n)
            return memcpy(dst, src, n);
        // overlapping, destination above source: copy backwards
        d += n - 1;
        s += n - 1;
        asm volatile("std; rep movsb; cld" : "+D"(d), "+S"(s), "+c"(n) : : "memory");
        return dst;
    }

    void* memset(void* dst, int value, std::size_t n)
    {
        void* ret = dst;
        asm volatile("rep stosb" : "+D"(dst), "+c"(n) : "a"(value) : "memory");
        return ret;
    }

    int memcmp(const void* a, const void* b, std::size_t n)
    {
        auto* x = static_cast<const unsigned char*>(a);
        auto* y = static_cast<const unsigned char*>(b);
        for (std::size_t i = 0; i < n; ++i)
            if (x[i] != y[i])
                return x[i] < y[i] ? -1 : 1;
        return 0;
    }
}
