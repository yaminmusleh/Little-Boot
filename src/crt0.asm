; =====================================================================
;  crt0.asm - C++ kernel start-up (assembled as an ELF object and linked
;  first by kernel.ld, so _start is at KERNEL_BASE = 0x20000)
;
;  Called from entry.asm with the cdecl argument BootInfo* on the stack.
;  Interrupts are off, segments are flat, the stack is the main kernel stack.
; =====================================================================
    bits    32

    extern  kmain
    extern  __bss_start
    extern  __bss_end
    extern  __init_array_start
    extern  __init_array_end

    section .text.start
    global  _start

_start:
    xor     ebp, ebp                ; end of the frame-pointer chain

    ; The flat binary has no .bss in it: clear it ourselves.
    cld
    mov     edi, __bss_start
    mov     ecx, __bss_end
    sub     ecx, edi
    xor     eax, eax
    rep     stosb

    ; Global constructors
    mov     ebx, __init_array_start
.ctor:
    cmp     ebx, __init_array_end
    jae     .ctors_done
    call    [ebx]
    add     ebx, 4
    jmp     .ctor
.ctors_done:

    push    dword [esp + 4]         ; BootInfo* -> argument of kmain
    call    kmain

.hang:                              ; kmain is [[noreturn]]
    cli
    hlt
    jmp     .hang

    section .note.GNU-stack noalloc noexec nowrite progbits
