
    bits   32

%assign IRQ_COUNT 16

IRQ_VECTOR_BASE equ PIC1_OFFSET         ; IRQ0 = vector 32

IRQF_IRQ        equ 32                  ; offset of the IRQ number in the frame
IRQF_EIP        equ 36
IRQF_CS         equ 40
IRQF_EFLAGS     equ 44


; ------------------------------------------------------------
; irq_install_gates - put IRQ0-15 into IDT vectors 32-47
;   Called by idt_init. All registers preserved.
; ------------------------------------------------------------
irq_install_gates:
    pushad
    xor    ecx, ecx
.loop:
    lea    eax, [ecx + IRQ_VECTOR_BASE]
    mov    ebx, [irq_stub_table + ecx * 4]
    mov    dl, IDT_GATE_INT32
    call   idt_set_gate
    inc    ecx
    cmp    ecx, IRQ_COUNT
    jb     .loop
    popad
    ret


; ------------------------------------------------------------
; irq_register - attach a handler to an IRQ line
;   EAX = IRQ number (0-15), EBX = handler address (see convention)
;   Returns CF = 1 (nothing changed) if the IRQ is out of range or the
;   handler is NULL. Does NOT unmask the line: call pic_clear_mask.
;   All registers preserved.
; ------------------------------------------------------------
irq_register:
    cmp    eax, IRQ_COUNT
    jae    .fail
    test   ebx, ebx
    jz     .fail
    mov    [irq_handlers + eax * 4], ebx   ; one aligned dword store: atomic
    clc
    ret
.fail:
    stc
    ret


; ------------------------------------------------------------
; irq_unregister - detach the handler from an IRQ line
;   EAX = IRQ number (0-15). Returns CF = 1 if out of range.
;   Mask the line first (pic_set_mask) if the device may still fire.
;   All registers preserved.
; ------------------------------------------------------------
irq_unregister:
    cmp    eax, IRQ_COUNT
    jae    .fail
    mov    dword [irq_handlers + eax * 4], 0
    clc
    ret
.fail:
    stc
    ret


; ------------------------------------------------------------
; irq_common - shared body of all 16 stubs (entered with IF = 0)
; ------------------------------------------------------------
irq_common:
    pushad
    cld                                 ; SysV rule: DF clear inside handlers
    mov    eax, [esp + IRQF_IRQ]

    cmp    eax, 7
    je     .maybe_spurious_master
    cmp    eax, 15
    je     .maybe_spurious_slave

.dispatch:                              ; EAX = IRQ number
    inc    dword [irq_counts + eax * 4]
    mov    ecx, [irq_handlers + eax * 4]
    test   ecx, ecx
    jz     .unhandled

    mov    edx, esp                     ; frame pointer
    push   edx                          ; arg 2: irq_frame_t *
    push   eax                          ; arg 1: irq number
    call   ecx
    add    esp, 8

    mov    eax, [esp + IRQF_IRQ]        ; handler may have clobbered EAX
    call   pic_send_eoi
    jmp    .return

.unhandled:
    ; Nobody registered a handler, yet the line is unmasked. Count it,
    ; mask the line so a level-triggered device cannot storm us, and
    ; acknowledge so the PIC does not wedge.
    inc    dword [irq_unhandled]
    call   pic_set_mask                 ; EAX still = IRQ number
    call   pic_send_eoi
    jmp    .return

; Spurious IRQ7: the master raised IRQ7 but ISR bit 7 is clear.
; A spurious interrupt must NOT be acknowledged.
.maybe_spurious_master:
    call   pic_read_isr                 ; clobbers EAX
    test   al, 0x80
    mov    eax, 7                       ; (MOV leaves the flags alone)
    jnz    .dispatch
    inc    dword [irq_spurious]
    jmp    .return

; Spurious IRQ15: the slave raised IRQ15 but its ISR bit 7 is clear.
; The slave gets no EOI, but the master DID see the cascade (IRQ2)
; and needs one.
.maybe_spurious_slave:
    call   pic_read_isr
    test   ah, 0x80
    mov    eax, 15
    jnz    .dispatch
    inc    dword [irq_spurious + 4]
    mov    al, PIC_EOI
    out    PIC1_COMMAND, al
    jmp    .return

.return:
    popad
    add    esp, 4                       ; drop the IRQ number pushed by the stub
    iretd


; ------------------------------------------------------------
; The 16 stubs. NASM generates irq_stub_0 .. irq_stub_15.
; ------------------------------------------------------------
%assign n 0
%rep IRQ_COUNT
irq_stub_ %+ n:
    push   dword n
    jmp    irq_common
%assign n n+1
%endrep

irq_stub_table:
%assign n 0
%rep IRQ_COUNT
    dd     irq_stub_ %+ n
%assign n n+1
%endrep


; ------------------------------------------------------------
; Data
; ------------------------------------------------------------
align 4
irq_handlers:   times IRQ_COUNT dd 0    ; registered handler per IRQ (0 = none)
irq_counts:     times IRQ_COUNT dd 0    ; delivered (non-spurious) IRQs per line
irq_spurious:   dd 0, 0                 ; [0] = spurious IRQ7, [1] = spurious IRQ15
irq_unhandled:  dd 0                    ; IRQs that arrived with no handler







; Notes:

; =====================================================================
;  irq.asm - hardware interrupt stubs (IRQ0-15) and dispatcher
;
;  Flow of one interrupt:
;
;    CPU pushes EFLAGS, CS, EIP          (no error code for IRQs)
;    irq_stub_N:   push N ; jmp irq_common
;    irq_common:   pushad, cld, spurious check (IRQ7/15 only),
;                  call the registered handler, send EOI,
;                  popad, drop N, iretd
;
;  Stack inside irq_common right after PUSHAD (ESP -> frame):
;
;      [esp +  0]  edi          <- "frame pointer" given to handlers
;      [esp +  4]  esi
;      [esp +  8]  ebp
;      [esp + 12]  esp (value before PUSHAD, ignored by POPAD)
;      [esp + 16]  ebx
;      [esp + 20]  edx
;      [esp + 24]  ecx
;      [esp + 28]  eax
;      [esp + 32]  IRQ number   (pushed by the stub)
;      [esp + 36]  eip          \
;      [esp + 40]  cs            > pushed by the CPU
;      [esp + 44]  eflags       /
;
;  HANDLER CALLING CONVENTION (assembly or C, cdecl):
;
;      void handler(uint32_t irq, irq_frame_t *frame);
;
;      [esp + 4] = IRQ number (0-15)
;      [esp + 8] = pointer to the saved-register frame above
;      A handler may clobber EAX, ECX, EDX (cdecl) - and in fact any
;      register, because irq_common has saved all of them - but it
;      must return with RET and the stack as it found it. It runs with
;      IF = 0: it must not execute STI, and it must not call routines
;      that use shared state (e.g. print_char, which is not reentrant).
;      The EOI is sent by irq_common AFTER the handler returns; the
;      handler must not send it.
;
;  Segment registers are not saved: the kernel is flat and ring-0
;  only, so DS/ES/FS/GS/SS never change.
; =====================================================================