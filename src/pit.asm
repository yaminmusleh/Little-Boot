; =====================================================================
;  pit.asm - 8253/8254 programmable interval timer, channel 0 -> IRQ0
;
;  - ~100 Hz tick, 64-bit tick counter
;  - uptime clock drawn straight into the title bar (never goes
;    through print_char, so it cannot corrupt terminal state)
; =====================================================================
    bits   32

PIT_CHANNEL0    equ 0x40
PIT_COMMAND     equ 0x43

PIT_BASE_HZ     equ 1193182             ; input clock: 1.193182 MHz
PIT_HZ          equ 100                 ; requested tick rate

; Divisor = base / rate, rounded to nearest:
;   (1193182 + 50) / 100 = 11932   ->   1193182 / 11932 = 99.9985 Hz
PIT_DIVISOR     equ (PIT_BASE_HZ + PIT_HZ / 2) / PIT_HZ

%if PIT_DIVISOR < 1 || PIT_DIVISOR > 65535
    %error "PIT_HZ gives a divisor outside the 16-bit range"
%endif

; Command byte 0x34 = 00 11 010 0
;   channel 0 | access lobyte/hibyte | mode 2 (rate generator) | binary
PIT_CMD_CH0_RATE equ 0x34

; Title bar clock: "up HH:MM:SS" (11 cells) at columns 62-72,
; in the blank stretch between the title text and the version tag.
PIT_CLOCK_COL   equ 62
PIT_CLOCK_LEN   equ 11
PIT_CLOCK_ATTR  equ C_TITLE_DECO


; ------------------------------------------------------------
; pit_init - program channel 0, register the IRQ0 handler, unmask IRQ0
;   Call after idt_init and pic_remap. Interrupts stay as they were
;   (off): nothing is delivered until the caller executes STI.
;   All registers preserved.
; ------------------------------------------------------------
pit_init:
    push   eax
    push   ebx
    pushfd
    cli

    mov    al, PIT_CMD_CH0_RATE
    out    PIT_COMMAND, al
    mov    ax, PIT_DIVISOR
    out    PIT_CHANNEL0, al             ; low byte
    mov    al, ah
    out    PIT_CHANNEL0, al             ; high byte

    mov    dword [pit_ticks], 0
    mov    dword [pit_ticks + 4], 0
    mov    dword [pit_subticks], 0
    mov    dword [pit_uptime], 0

    mov    eax, 0                       ; IRQ0
    mov    ebx, pit_irq_handler
    call   irq_register
    mov    eax, 0
    call   pic_clear_mask

    popfd
    pop    ebx
    pop    eax
    ret


; ------------------------------------------------------------
; pit_irq_handler - IRQ0 (see irq.asm for the calling convention)
;   Runs 100 times a second with IF = 0. Touches only its own
;   counters and the 11 title-bar cells.
; ------------------------------------------------------------
pit_irq_handler:
    add    dword [pit_ticks], 1         ; 64-bit increment
    adc    dword [pit_ticks + 4], 0

    inc    dword [pit_subticks]
    cmp    dword [pit_subticks], PIT_HZ
    jb     .blit
    mov    dword [pit_subticks], 0
    inc    dword [pit_uptime]
    call   pit_render_clock
.blit:
    call   pit_blit_clock               ; redrawn every tick: self-heals
    ret                                 ; after a screen clear


; pit_render_clock - format pit_uptime as "up HH:MM:SS" into pit_clock_text
pit_render_clock:
    mov    eax, [pit_uptime]
    xor    edx, edx
    mov    ecx, 60
    div    ecx                          ; EAX = total minutes, EDX = seconds
    mov    ebx, edx                     ; EBX = seconds
    xor    edx, edx
    div    ecx                          ; EAX = total hours,   EDX = minutes
    mov    esi, edx                     ; ESI = minutes
    xor    edx, edx
    mov    ecx, 100
    div    ecx                          ; EDX = hours mod 100

    mov    edi, pit_clock_text + 3
    mov    eax, edx
    call   pit_put_2d                   ; HH
    inc    edi                          ; skip ':'
    mov    eax, esi
    call   pit_put_2d                   ; MM
    inc    edi                          ; skip ':'
    mov    eax, ebx
    call   pit_put_2d                   ; SS
    ret


; pit_put_2d - EAX (0-99) -> two ASCII digits at [EDI]; EDI += 2
pit_put_2d:
    xor    edx, edx
    mov    ecx, 10
    div    ecx
    add    al, '0'
    mov    [edi], al
    add    dl, '0'
    mov    [edi + 1], dl
    add    edi, 2
    ret


; pit_blit_clock - copy pit_clock_text into the title bar
pit_blit_clock:
    mov    esi, pit_clock_text
    mov    edi, VGA_MEMORY + TITLE_ROW * ROW_BYTES + PIT_CLOCK_COL * 2
    mov    ecx, PIT_CLOCK_LEN
    mov    ah, PIT_CLOCK_ATTR
.l:
    lodsb
    mov    [edi], ax
    add    edi, 2
    loop   .l
    ret


; ------------------------------------------------------------
; pit_get_ticks - read the 64-bit tick counter atomically
;   Returns EDX:EAX. Interrupts are briefly disabled so IRQ0 cannot
;   update the two halves between our two reads; IF is restored to
;   whatever it was. Other registers preserved.
; ------------------------------------------------------------
pit_get_ticks:
    pushfd
    cli
    mov    eax, [pit_ticks]
    mov    edx, [pit_ticks + 4]
    popfd
    ret


; ------------------------------------------------------------
; pit_get_uptime - seconds since pit_init (counted in whole PIT_HZ
;   groups of ticks). Returns EAX. Other registers preserved.
; ------------------------------------------------------------
pit_get_uptime:
    mov    eax, [pit_uptime]            ; aligned dword read: atomic
    ret


; ------------------------------------------------------------
; pit_sleep_ticks - idle (HLT) for EAX timer ticks
;   Sleeps between n-1 and n tick periods (we do not know where in the
;   current tick we start). Needs IF = 1 so IRQ0 can wake the CPU; if
;   IF = 0 it returns at once rather than hang. All registers preserved.
; ------------------------------------------------------------
pit_sleep_ticks:
    push   eax
    push   ebx
    push   ecx
    pushfd
    pop    ecx
    test   ecx, 0x200                   ; EFLAGS.IF
    jz     .done
    mov    ebx, [pit_ticks]             ; low dword is enough for short waits
.wait:
    mov    ecx, [pit_ticks]
    sub    ecx, ebx                     ; unsigned difference survives wrap
    cmp    ecx, eax
    jae    .done
    hlt                                 ; woken by the next tick (<= 10 ms)
    jmp    .wait
.done:
    pop    ecx
    pop    ebx
    pop    eax
    ret


; ------------------------------------------------------------
; Data
; ------------------------------------------------------------
align 4
pit_ticks:      dd 0, 0                 ; 64-bit tick counter (low, high)
pit_subticks:   dd 0                    ; ticks within the current second
pit_uptime:     dd 0                    ; whole seconds

pit_clock_text: db "up 00:00:00"