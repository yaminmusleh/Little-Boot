    bits   32

; PIC I/O ports
PIC1_COMMAND equ 0x20
PIC1_DATA    equ 0x21
PIC2_COMMAND equ 0xA0
PIC2_DATA    equ 0xA1

; End of interrupt command
PIC_EOI      equ 0x20

; Remapped interrupt vectors
PIC1_OFFSET  equ 0x20
PIC2_OFFSET  equ 0x28

; ------------------------------------------------------------
; pic_remap
; Remap master PIC to vectors 32-39
; Remap slave PIC to vectors 40-47
; Mask all IRQs initially
; ------------------------------------------------------------

pic_remap:
    ; Save current interrupt state
    pushfd
    cli    

    ; Start initialization sequence
    mov    al, 0x11
    out    PIC1_COMMAND, al
    out    PIC2_COMMAND, al

    ; Set vector offsets
    mov    al, PIC1_OFFSET
    out    PIC1_DATA, al

    mov    al, PIC2_OFFSET
    out    PIC2_DATA, al

    ; Tell master PIC that slave is connected to IRQ2
    mov    al, 0x04
    out    PIC1_DATA, al

    ; Tell slave PIC its cascade identity
    mov    al, 0x02
    out    PIC2_DATA, al

    ; Set 8086 mode
    mov    al, 0x01
    out    PIC1_DATA, al
    out    PIC2_DATA, al

    ; Mask all IRQs
    mov    al, 0xFF
    out    PIC1_DATA, al
    out    PIC2_DATA, al

    ; Restore previous interrupt state
    popfd  
    ret    

; ------------------------------------------------------------
; pic_send_eoi
; EAX = IRQ number (0-15)
; ------------------------------------------------------------

pic_send_eoi:
    cmp    eax, 8
    jb     .master

    ; IRQ8-15: acknowledge slave first
    mov    al, PIC_EOI
    out    PIC2_COMMAND, al

.master:
    mov    al, PIC_EOI
    out    PIC1_COMMAND, al
    ret    