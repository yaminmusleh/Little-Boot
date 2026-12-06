; =====================================================================
;  pic.asm - 8259A programmable interrupt controller (master + slave)
;
;  IRQ0-7  -> vectors 32-39  (master)
;  IRQ8-15 -> vectors 40-47  (slave, cascaded on master IRQ2)
;
;  Calling convention for every routine in this file:
;    - arguments in EAX / AX as documented
;    - all registers are preserved, except where a return value is
;      documented (then only that register is changed)
; =====================================================================
    bits   32

; PIC I/O ports
PIC1_COMMAND equ 0x20
PIC1_DATA    equ 0x21
PIC2_COMMAND equ 0xA0
PIC2_DATA    equ 0xA1

; Commands
PIC_EOI      equ 0x20           ; end of interrupt
PIC_READ_ISR equ 0x0B           ; OCW3: next read of the command port = ISR

; Remapped interrupt vectors
PIC1_OFFSET  equ 0x20
PIC2_OFFSET  equ 0x28

; Port 0x80 is the POST-code port: a write to it takes ~1 us on real
; hardware and is the traditional way to give a slow 8259 time to settle.
IO_WAIT_PORT equ 0x80


; ------------------------------------------------------------
; pic_io_wait - tiny delay between PIC initialisation writes
; ------------------------------------------------------------
pic_io_wait:
    out    IO_WAIT_PORT, al
    ret


; ------------------------------------------------------------
; pic_remap
; Remap master PIC to vectors 32-39
; Remap slave PIC to vectors 40-47
; Mask all IRQs initially
; Leaves the interrupt flag as it found it (call with IF = 0).
; ------------------------------------------------------------

pic_remap:
    push   eax
    pushfd
    cli

    ; ICW1: start initialisation, ICW4 will follow
    mov    al, 0x11
    out    PIC1_COMMAND, al
    call   pic_io_wait
    out    PIC2_COMMAND, al
    call   pic_io_wait

    ; ICW2: vector offsets
    mov    al, PIC1_OFFSET
    out    PIC1_DATA, al
    call   pic_io_wait
    mov    al, PIC2_OFFSET
    out    PIC2_DATA, al
    call   pic_io_wait

    ; ICW3: master has a slave on IRQ2 (bit 2); slave's cascade ID is 2
    mov    al, 0x04
    out    PIC1_DATA, al
    call   pic_io_wait
    mov    al, 0x02
    out    PIC2_DATA, al
    call   pic_io_wait

    ; ICW4: 8086/88 mode, normal EOI
    mov    al, 0x01
    out    PIC1_DATA, al
    call   pic_io_wait
    out    PIC2_DATA, al
    call   pic_io_wait

    ; OCW1: mask every IRQ (drivers unmask their own line later)
    mov    al, 0xFF
    out    PIC1_DATA, al
    out    PIC2_DATA, al

    popfd
    pop    eax
    ret


; ------------------------------------------------------------
; pic_set_mask - MASK (disable) one IRQ line
;   EAX = IRQ number (0-15). Out-of-range values are ignored.
; ------------------------------------------------------------
pic_set_mask:
    cmp    eax, 15
    ja     .invalid

    push   eax
    push   ecx
    push   edx
    pushfd
    cli                             ; read-modify-write must not be interrupted

    mov    ecx, eax
    mov    dx, PIC1_DATA
    cmp    ecx, 8
    jb     .rmw
    sub    ecx, 8
    mov    dx, PIC2_DATA
.rmw:
    in     al, dx
    bts    eax, ecx                 ; ECX is 0-7 here, only AL changes
    out    dx, al

    popfd
    pop    edx
    pop    ecx
    pop    eax
.invalid:
    ret


; ------------------------------------------------------------
; pic_clear_mask - UNMASK (enable) one IRQ line
;   EAX = IRQ number (0-15). Out-of-range values are ignored.
;   Unmasking IRQ8-15 also unmasks the cascade line (master IRQ2),
;   otherwise the slave could never reach the CPU.
; ------------------------------------------------------------
pic_clear_mask:
    cmp    eax, 15
    ja     .invalid

    push   eax
    push   ecx
    push   edx
    pushfd
    cli

    mov    ecx, eax
    mov    dx, PIC1_DATA
    cmp    ecx, 8
    jb     .rmw
    sub    ecx, 8
    mov    dx, PIC2_DATA

    ; slave IRQ: make sure the cascade input on the master is open
    in     al, PIC1_DATA
    btr    eax, 2
    out    PIC1_DATA, al
.rmw:
    in     al, dx
    btr    eax, ecx
    out    dx, al

    popfd
    pop    edx
    pop    ecx
    pop    eax
.invalid:
    ret


; ------------------------------------------------------------
; pic_get_mask - read both mask registers
;   Returns AX: bit n set = IRQ n masked (bits 0-7 master, 8-15 slave)
;   Upper half of EAX is zeroed.
; ------------------------------------------------------------
pic_get_mask:
    xor    eax, eax
    in     al, PIC2_DATA
    mov    ah, al
    in     al, PIC1_DATA
    ret


; ------------------------------------------------------------
; pic_write_mask - write both mask registers
;   AX: bit n set = IRQ n masked
; ------------------------------------------------------------
pic_write_mask:
    push   eax
    out    PIC1_DATA, al
    mov    al, ah
    out    PIC2_DATA, al
    pop    eax
    ret


; ------------------------------------------------------------
; pic_read_isr - read the In-Service Registers
;   Returns AX: bit n set = IRQ n is currently being serviced
;   (bits 0-7 master, 8-15 slave). Clobbers EAX only.
;   Used to detect spurious IRQ7 / IRQ15.
; ------------------------------------------------------------
pic_read_isr:
    mov    al, PIC_READ_ISR
    out    PIC2_COMMAND, al
    out    PIC1_COMMAND, al
    in     al, PIC2_COMMAND
    mov    ah, al
    in     al, PIC1_COMMAND
    ret


; ------------------------------------------------------------
; pic_send_eoi - acknowledge the interrupt that is being serviced
;   EAX = IRQ number (0-15)
;   IRQ0-7 : EOI to the master only
;   IRQ8-15: EOI to the slave FIRST, then to the master (the master
;            saw the slave through its IRQ2 cascade input)
;   All registers preserved.
; ------------------------------------------------------------
pic_send_eoi:
    push   eax
    cmp    eax, 8
    jb     .master

    mov    al, PIC_EOI
    out    PIC2_COMMAND, al

.master:
    mov    al, PIC_EOI
    out    PIC1_COMMAND, al
    pop    eax
    ret