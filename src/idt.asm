
bits 32

IDT_ENTRIES equ 256
CODE_SEG    equ 0x08

idt_init:
    ; Fill all 256 IDT entries with the default handler.
    mov ecx, IDT_ENTRIES
    mov edi, idt_start

.fill_idt:
    mov eax, isr_unhandled

    ; Offset bits 0-15
    mov word [edi], ax

    ; Kernel code segment
    mov word [edi + 2], CODE_SEG

    ; Reserved byte
    mov byte [edi + 4], 0

    ; Present, ring 0, 32-bit interrupt gate
    mov byte [edi + 5], 0x8E

    ; Offset bits 16-31
    shr eax, 16
    mov word [edi + 6], ax

    add edi, 8
    loop .fill_idt

    lidt [idt_descriptor]
    ret

; ------------------------------------------------------------
; Default interrupt handler
; ------------------------------------------------------------

isr_unhandled:
    cli
.halt:
    hlt
    jmp .halt

; ------------------------------------------------------------
; IDT storage: 256 entries * 8 bytes = 2048 bytes
; ------------------------------------------------------------

align 16

idt_start:
    times IDT_ENTRIES * 8 db 0
idt_end:

idt_descriptor:
    dw idt_end - idt_start - 1
    dd idt_start
