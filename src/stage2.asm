; Symbol map for the backtrace symbol table (tools/mksyms.py reads it).
[map symbols build/stage2.map]

STAGE2_ORG  equ 0x8000
CODE_SEG    equ 0x08
DATA_SEG    equ 0x10

    bits    16
    org     STAGE2_ORG

start:
    cli     
    xor     ax, ax
    mov     ds, ax
    mov     es, ax
    mov     ss, ax
    mov     sp, 0x7C00
    cld     

    ; Force 80x25 colour text mode (also clears the screen)
    mov     ax, 0x0003
    int     0x10
    cli     ; the BIOS may have re-enabled interrupts

    ; Enable A20 (fast gate)
    in      al, 0x92
    or      al, 00000010b
    and     al, 11111110b  ; never set bit 0: that resets the CPU
    out     0x92, al

    lgdt    [gdt_descriptor]

    mov     eax, cr0
    or      eax, 1
    mov     cr0, eax

    jmp     CODE_SEG:protected_mode_entry

; =====================================================================
;  Global Descriptor Table (flat 4 GB code + data)
; =====================================================================
gdt_start:

gdt_null:
    dq      0

gdt_code:
    dw      0xFFFF                  ; limit 0-15
    dw      0                       ; base 0-15
    db      0                       ; base 16-23
    db      10011010b               ; present, ring 0, code, readable
    db      11001111b               ; 4 KB granularity, 32-bit, limit 16-19
    db      0                       ; base 24-31

gdt_data:
    dw      0xFFFF
    dw      0
    db      0
    db      10010010b               ; present, ring 0, data, writable
    db      11001111b
    db      0

; Two 32-bit TSS descriptors (selectors 0x18 and 0x20). The base addresses are
; filled in at run time by tss_init (tss.asm); everything else is fixed.
;   limit 0x67 = a 104-byte TSS, byte granularity, access 0x89 = present,
;   ring 0, "32-bit TSS (available)".
; Selector 0x28 and up is therefore still outside the GDT ('crash gp' relies on it).
gdt_tss_main:
    dw      0x0067
    dw      0                       ; base 0-15   (patched)
    db      0                       ; base 16-23  (patched)
    db      10001001b
    db      0
    db      0                       ; base 24-31  (patched)

gdt_tss_df:
    dw      0x0067
    dw      0
    db      0
    db      10001001b
    db      0
    db      0

gdt_end:

gdt_descriptor:
    dw      gdt_end - gdt_start - 1
    dd      gdt_start


    ; =====================================================================
    ;  32-bit protected mode
    ; =====================================================================
    bits    32

protected_mode_entry:
    mov     ax, DATA_SEG
    mov     ds, ax
    mov     es, ax
    mov     fs, ax
    mov     gs, ax
    mov     ss, ax
    mov     esp, STACK_TOP
    cld     

    ; Everything from here on is the kernel: entry.asm brings up the TSS,
    ; IDT, PIC, PIT and terminal, then calls the C++ kernel (kmain), which
    ; starts the shell. Interrupts are still OFF (IF = 0 since the CLI above).
    jmp     kernel_entry            ; never returns


%include "src/entry.asm"
%include "src/tss.asm"
%include "src/terminal.asm"
%include "src/keyboard.asm"
%include "src/shell.asm"
%include "src/idt.asm"
%include "src/exceptions.asm"
%include "src/pic.asm"
%include "src/irq.asm"
%include "src/pit.asm"

stage2_end: