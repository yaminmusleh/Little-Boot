; =====================================================================
;  idt.asm - Interrupt Descriptor Table
;
;  Vectors  0-31 : CPU exceptions   -> exc_stub_N     (see exceptions.asm)
;                  (vector 8, #DF, is a task gate -> tss.asm)
;  Vectors 32-47 : hardware IRQ0-15 -> irq_stub_N     (see irq.asm)
;  Vectors 48-255: everything else  -> isr_unhandled  (panic screen)
; =====================================================================

bits 32

IDT_ENTRIES     equ 256
CODE_SEG        equ 0x08

; Gate attribute byte: present, ring 0, 32-bit INTERRUPT gate.
; (An interrupt gate clears IF on entry, so handlers run with
;  interrupts off and cannot be nested.)
IDT_GATE_INT32  equ 0x8E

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
    mov byte [edi + 5], IDT_GATE_INT32

    ; Offset bits 16-31
    shr eax, 16
    mov word [edi + 6], ax

    add edi, 8
    loop .fill_idt

    ; Hardware IRQ gates at vectors 32-47 (irq.asm), then the CPU
    ; exception gates at vectors 0-31 (exceptions.asm).
    call irq_install_gates
    call exception_install_gates
    call tss_install_df_gate        ; vector 8 becomes a task gate (tss.asm)

    lidt [idt_descriptor]
    ret

; ------------------------------------------------------------
; idt_set_gate - install one gate
;   EAX = vector (0-255)
;   EBX = handler address
;   DL  = attribute byte (normally IDT_GATE_INT32)
;   Returns CF = 1 (and changes nothing) if the vector is out of range.
;   All registers preserved.
; ------------------------------------------------------------
idt_set_gate:
    cmp eax, IDT_ENTRIES
    jae .invalid

    push eax
    push edi

    lea edi, [idt_start + eax * 8]
    mov word [edi], bx              ; offset bits 0-15
    mov word [edi + 2], CODE_SEG
    mov byte [edi + 4], 0
    mov byte [edi + 5], dl
    mov eax, ebx
    shr eax, 16
    mov word [edi + 6], ax          ; offset bits 16-31

    pop edi
    pop eax
    clc
    ret

.invalid:
    stc
    ret

; ------------------------------------------------------------
; Default interrupt handler (vectors 48-255)
;   The CPU does not say which vector fired, so the panic screen is
;   shown with the "unknown vector" marker. Vectors 48-255 never push
;   an error code, so push the usual dummy.
; ------------------------------------------------------------

isr_unhandled:
    push dword 0                    ; dummy error code
    push dword EX_VECTOR_UNKNOWN
    jmp exception_common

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