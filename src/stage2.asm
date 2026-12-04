    bits    16
    org     0x8000

CODE_SEG equ 0x08
DATA_SEG equ 0x10

start:
    mov     ah, 0x0E
    mov     al, 'S'
    mov     bx, 0x0007
    int     0x10
    cli     
    xor     ax, ax
    mov     ds, ax
    mov     es, ax
    mov     ss, ax
    mov     sp, 0x7C00
    cld     

    ; Enable A20
    in      al, 0x92
    or      al, 00000010b
    and     al, 11111110b
    out     0x92, al

    ; Load GDT
    lgdt    [gdt_descriptor]

    ; Enable protected mode
    mov     eax, cr0
    or      eax, 1
    mov     cr0, eax

    ; Far jump into 32-bit code
    jmp     CODE_SEG:protected_mode_entry


; =================================
; GLOBAL DESCRIPTOR TABLE
; =================================

gdt_start:

gdt_null:
    dq      0

gdt_code:
    dw      0xFFFF
    dw      0
    db      0
    db      10011010b
    db      11001111b
    db      0

gdt_data:
    dw      0xFFFF
    dw      0
    db      0
    db      10010010b
    db      11001111b
    db      0

gdt_end:

gdt_descriptor:
    dw      gdt_end - gdt_start - 1
    dd      gdt_start


; =================================
; 32-BIT PROTECTED MODE
; =================================

    bits    32

protected_mode_entry:

    mov     ax, DATA_SEG
    mov     ds, ax
    mov     es, ax
    mov     fs, ax
    mov     gs, ax
    mov     ss, ax

    mov     esp, 0x90000
    cld     

    ; Initialize terminal
    call    terminal_init

    ; Welcome message
    mov     esi, protected_message
    call    print
    call    print_newline

    ; Hexadecimal test
    mov     esi, hex_message
    call    print

    mov     eax, 0x1234ABCD
    call    print_hex
    call    print_newline

    ; Decimal test
    mov     esi, decimal_message
    call    print

    mov     eax, 123456
    call    print_dec
    call    print_newline

.halt:
    cli     
    hlt     
    jmp     .halt


; =================================
; TERMINAL MESSAGES
; =================================

protected_message:
    db      "Little Boot 32-bit Terminal", 0

hex_message:
    db      "Hexadecimal: 0x", 0

decimal_message:
    db      "Decimal: ", 0


; =================================
; TERMINAL IMPLEMENTATION
; =================================

%include "src/terminal.asm"