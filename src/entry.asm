; =====================================================================
;  entry.asm - kernel entry point (assembly side)
;
;  stage2.asm switches to 32-bit protected mode and jumps here with flat
;  segments, ESP = STACK_TOP and IF = 0. From here the boot is:
;
;     kernel_entry  (this file)  CPU-level bring-up, in this order:
;         tss_init        GDT TSS descriptors + LTR      (tss.asm)
;         idt_init        exceptions, IRQ gates, #DF task gate
;         pic_remap       IRQs -> vectors 32-47, all masked
;         pit_init        100 Hz timer, IRQ0 handler
;         terminal_init   palette, cursor, chrome
;         boot_info       filled in, passed to the C++ kernel
;     _start        (crt0.asm, 0x20000)  clear .bss, constructors
;     kmain         (kmain.cpp)  serial, symbols, publishes its hooks into
;                   boot_info, sets IF, calls shell_main
;
;  If the C++ kernel is broken or missing, the assembly exception handlers
;  are already installed: you get the register panic screen (page 1) and the
;  hooks stay empty (boot_info.kernel_ready = 0), so nothing here depends on
;  the C++ side.
; =====================================================================
    bits    32

STACK_TOP           equ 0x90000         ; main kernel stack (grows down)
KERNEL_BASE         equ 0x20000         ; _start of the C++ kernel (kernel.ld)
SYMTAB_BASE         equ 0x40000         ; symbol table (tools/mksyms.py)
PANIC_STACK_TOP     equ 0x7F000         ; 8 KB stack the panic screen runs on
DF_STACK_TOP        equ 0x80000         ; 4 KB stack of the #DF task

BOOTINFO_MAGIC      equ 0x4942424C      ; "LBBI"

; --- boot_info field offsets (must match lb::BootInfo in boot_info.hpp) ---
BI_MAGIC            equ 0
BI_VERSION          equ 4
BI_STAGE2_START     equ 8
BI_STAGE2_END       equ 12
BI_MEM_KB           equ 16
BI_SHELL_ENTRY      equ 20
BI_SYMTAB           equ 24
BI_STACK_TOP        equ 28
BI_KERNEL_READY     equ 32              ; set by kmain
BI_SERIAL_READY     equ 36
BI_FN_CRASH_REPORT  equ 40              ; void (const ExceptionFrame*)
BI_FN_PANIC_PAGE    equ 44              ; void (const ExceptionFrame*)
BI_FN_SERIAL_LOG    equ 48              ; void (const char*)
BI_FN_CRASH_TEST    equ 52              ; void (uint32_t)
BI_FN_TRACE_STRIP   equ 56              ; void (const ExceptionFrame*)
BI_SIZE             equ 60


kernel_entry:
    call    tss_init
    call    idt_init
    call    pic_remap
    call    pit_init
    call    terminal_init

    call    get_memory_kb               ; EAX = RAM in KB (CMOS)
    mov     [boot_info + BI_MEM_KB], eax

    ; Zero 4 KB of stack below us. The init calls above left return addresses
    ; behind; the C++ frames built next would inherit them in their unused
    ; slots, and the backtrace scan could not tell them from live frames.
    cld
    lea     edi, [esp - 0x1000]
    mov     ecx, 0x1000 / 4
    xor     eax, eax
    rep     stosd

    push    dword boot_info             ; cdecl: kmain(BootInfo*)
    call    KERNEL_BASE                 ; crt0 _start -> kmain; never returns
    add     esp, 4

kernel_halt:
    cli
.h: hlt
    jmp     .h


align 4
boot_info:
    dd      BOOTINFO_MAGIC              ;  0 magic
    dd      1                           ;  4 version
    dd      STAGE2_ORG                  ;  8 stage2_start
    dd      stage2_end                  ; 12 stage2_end
    dd      0                           ; 16 mem_kb          (filled above)
    dd      shell_main                  ; 20 shell_entry
    dd      SYMTAB_BASE                 ; 24 symtab_addr
    dd      STACK_TOP                   ; 28 stack_top
    times 7 dd 0                        ; 32..59: kernel_ready, serial_ready, hooks (kmain)
%if ($ - boot_info) != BI_SIZE
    %error "boot_info size does not match BI_SIZE / lb::BootInfo"
%endif
