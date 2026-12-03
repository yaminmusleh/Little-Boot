
bits 16
org 0x8000

CODE_SEG equ 0x08
DATA_SEG equ 0x10

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    cld

    ; Enable A20 using the fast A20 gate
    in al, 0x92
    or al, 00000010b
    and al, 11111110b
    out 0x92, al

    ; Load the Global Descriptor Table
    lgdt [gdt_descriptor]

    ; Enable protected mode (CR0 bit 0)
    mov eax, cr0
    or eax, 1
    mov cr0, eax

    ; Far jump: reload CS and enter 32-bit code
    jmp CODE_SEG:protected_mode_entry


; --------------------------------
; Global Descriptor Table
; --------------------------------

gdt_start:

gdt_null:
    dq 0

gdt_code:
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10011010b
    db 11001111b
    db 0x00

gdt_data:
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10010010b
    db 11001111b
    db 0x00

gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start


; --------------------------------
; 32-bit Protected Mode
; --------------------------------

bits 32

protected_mode_entry:

    ; Initialize data segment registers
    mov ax, DATA_SEG
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; Initialize 32-bit stack
    mov esp, 0x90000
    cld

    ; Clear VGA text screen
    mov edi, 0xB8000
    mov ecx, 80 * 25
    mov ax, 0x0720

.clear:
    mov word [edi], ax
    add edi, 2
    loop .clear

    ; Print protected-mode message
    mov esi, protected_message
    mov edi, 0xB8000

.print:
    lodsb
    test al, al
    jz .halt

    mov ah, 0x0F
    stosw
    jmp .print

.halt:
    cli

.halt_loop:
    hlt
    jmp .halt_loop


protected_message:
    db "Little Boot: 32-bit Protected Mode is running!", 0
