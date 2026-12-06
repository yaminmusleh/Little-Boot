    bits      32

KEY_UP          equ 0x81
KEY_DOWN        equ 0x82

SC_LSHIFT       equ 0x2A
SC_RSHIFT       equ 0x36
SC_CTRL         equ 0x1D
SC_CAPS         equ 0x3A
SC_TABLE_SIZE   equ 58          ; scancodes 0x00 .. 0x39


keyboard_get_key:
    push      ebx
    push      edx

.wait:
    cmp       byte [kb_irq_enabled], 0
    jne       .wait_irq               ; IRQ1 mode: scancodes come from the ring buffer
    pause     
    in        al, 0x64                ; status register
    test      al, 1                   ; output buffer full?
    jz        .wait
    mov       ah, al
    in        al, 0x60                ; always read, even if we ignore it
    test      ah, 0x20                ; bit 5 = byte came from the mouse port
    jnz       .wait

.got_byte:
    ; AL = raw scancode (from either source)
    cmp       al, 0xE0                ; extended-key prefix
    jne       .not_prefix
    mov       byte [kb_extended], 1
    jmp       .wait

.not_prefix:
    mov       dl, [kb_extended]       ; DL = was this byte extended?
    mov       byte [kb_extended], 0

    test      al, 0x80                ; bit 7 set = key release
    jnz       .release

    ; ---------------- key press ----------------
    test      dl, dl
    jnz       .extended_press

    cmp       al, SC_LSHIFT
    je        .shift_down
    cmp       al, SC_RSHIFT
    je        .shift_down
    cmp       al, SC_CTRL
    je        .ctrl_down
    cmp       al, SC_CAPS
    je        .caps_toggle

    cmp       al, SC_TABLE_SIZE
    jae       .wait                   ; F-keys, keypad, ... ignored

    movzx     ebx, al
    mov       al, [scancode_lower + ebx]
    test      al, al
    jz        .wait

    ; Ctrl + letter -> control code 1..26
    cmp       byte [kb_ctrl], 0
    je        .no_ctrl
    cmp       al, 'a'
    jb        .no_ctrl
    cmp       al, 'z'
    ja        .no_ctrl
    sub       al, 'a' - 1
    jmp       .done

.no_ctrl:
    cmp       al, 'a'
    jb        .not_letter
    cmp       al, 'z'
    ja        .not_letter
    mov       dl, [kb_shift]          ; letters: Shift XOR CapsLock
    xor       dl, [kb_caps]
    jz        .done
    mov       al, [scancode_upper + ebx]
    jmp       .done

.not_letter:
    cmp       byte [kb_shift], 0      ; digits/symbols: Shift only
    je        .done
    mov       al, [scancode_upper + ebx]
    jmp       .done

.extended_press:
    cmp       al, 0x48
    je        .key_up
    cmp       al, 0x50
    je        .key_down
    cmp       al, SC_CTRL             ; right Ctrl
    je        .ctrl_down
    jmp       .wait

.key_up:
    mov       al, KEY_UP
    jmp       .done
.key_down:
    mov       al, KEY_DOWN
    jmp       .done

.shift_down:
    mov       byte [kb_shift], 1
    jmp       .wait
.ctrl_down:
    mov       byte [kb_ctrl], 1
    jmp       .wait
.caps_toggle:
    xor       byte [kb_caps], 1
    jmp       .wait

; ---------------- key release ----------------
.release:
    and       al, 0x7F
    cmp       al, SC_LSHIFT
    je        .shift_up
    cmp       al, SC_RSHIFT
    je        .shift_up
    cmp       al, SC_CTRL
    je        .ctrl_up
    jmp       .wait
.shift_up:
    mov       byte [kb_shift], 0
    jmp       .wait
.ctrl_up:
    mov       byte [kb_ctrl], 0
    jmp       .wait

.done:
    pop       edx
    pop       ebx
    ret       

; IRQ1 mode: take the next raw scancode from the ring buffer, sleeping
; (HLT) while it is empty. Interrupts are disabled between the empty
; check and HLT so an IRQ1 cannot slip in and be missed (STI delays
; interrupts by one instruction, so "sti ; hlt" is atomic). This path
; needs, and leaves, IF = 1 - the shell always runs that way.
.wait_irq:
    cli       
    call      keyboard_irq_pop        ; AL = scancode, CF = 1 if empty
    jnc       .irq_have
    sti       
    hlt       ; woken by IRQ1 or the 100 Hz timer tick
    jmp       .wait_irq
.irq_have:
    sti       
    jmp       .got_byte


; =====================================================================
;  Interrupt-driven input (IRQ1)
;
;  The driver has exactly ONE scancode source at a time:
;    kb_irq_enabled = 0  (default)  keyboard_get_key polls port 0x60
;    kb_irq_enabled = 1             IRQ1 handler reads port 0x60 into a
;                                   ring buffer; keyboard_get_key reads
;                                   the buffer instead and never touches
;                                   the port
;  keyboard_irq_enable / keyboard_irq_disable switch between them.
;  The scancode decoder (shift, caps, ctrl, E0 prefix) is shared.
; =====================================================================

KB_BUF_SIZE     equ 64                  ; must be a power of two (max 256)

; ---------------------------------------------------------------------
;  keyboard_irq_handler - IRQ1 (calling convention: see irq.asm)
;  Reads one raw scancode and appends it to the ring buffer. If the
;  buffer is full the byte is dropped and counted. Single producer
;  (this handler) / single consumer (keyboard_irq_pop): each side only
;  writes its own byte-sized index, so no locking is needed.
; ---------------------------------------------------------------------
keyboard_irq_handler:
    in        al, 0x64                ; status
    test      al, 1                   ; output buffer full?
    jz        .done                   ; nothing to read
    mov       ah, al
    in        al, 0x60                ; reading it re-arms the controller
    test      ah, 0x20                ; byte from the mouse port: not ours
    jnz       .done

    movzx     ecx, byte [kb_head]
    lea       edx, [ecx + 1]
    and       edx, KB_BUF_SIZE - 1    ; next head position
    cmp       dl, [kb_tail]
    je        .full
    mov       [kb_buffer + ecx], al
    mov       [kb_head], dl           ; publish after the data is stored
    ret       
.full:
    inc       dword [kb_dropped]
.done:
    ret       


; ---------------------------------------------------------------------
;  keyboard_irq_pop - take one raw scancode from the ring buffer
;  Returns AL = scancode and CF = 0, or CF = 1 if the buffer is empty.
;  Non-blocking. All other registers preserved.
; ---------------------------------------------------------------------
keyboard_irq_pop:
    push      ecx
    movzx     ecx, byte [kb_tail]
    cmp       cl, [kb_head]
    je        .empty
    mov       al, [kb_buffer + ecx]
    inc       ecx
    and       ecx, KB_BUF_SIZE - 1
    mov       [kb_tail], cl
    pop       ecx
    clc       
    ret       
.empty:
    pop       ecx
    stc       
    ret       


; ---------------------------------------------------------------------
;  keyboard_irq_flush - drop pending controller output and buffered
;  scancodes, forget a half-received E0 prefix. Call with IF = 0.
;  All registers preserved.
; ---------------------------------------------------------------------
keyboard_irq_flush:
    push      eax
    push      ecx
    mov       ecx, 16                 ; bounded: never spin on a stuck controller
.drain:
    in        al, 0x64
    test      al, 1
    jz        .drained
    in        al, 0x60
    loop      .drain
.drained:
    mov       byte [kb_head], 0
    mov       byte [kb_tail], 0
    mov       byte [kb_extended], 0
    pop       ecx
    pop       eax
    ret       


; ---------------------------------------------------------------------
;  keyboard_irq_enable - switch from polling to interrupt-driven input
;  Registers the handler, then unmasks IRQ1. No-op if already enabled.
;  All registers preserved.
; ---------------------------------------------------------------------
keyboard_irq_enable:
    push      eax
    push      ebx
    pushfd    
    cli       
    cmp       byte [kb_irq_enabled], 0
    jne       .out

    call      keyboard_irq_flush
    mov       eax, 1                  ; IRQ1
    mov       ebx, keyboard_irq_handler
    call      irq_register
    mov       byte [kb_irq_enabled], 1    ; from now on the decoder reads the buffer
    mov       eax, 1
    call      pic_clear_mask          ; last: the line goes live only now
.out:
    popfd     
    pop       ebx
    pop       eax
    ret       


; ---------------------------------------------------------------------
;  keyboard_irq_disable - back to polling
;  Masks IRQ1 FIRST so the handler can no longer race the polling
;  code for port 0x60. No-op if already disabled.
;  All registers preserved.
; ---------------------------------------------------------------------
keyboard_irq_disable:
    push      eax
    pushfd    
    cli       
    cmp       byte [kb_irq_enabled], 0
    je        .out

    mov       eax, 1
    call      pic_set_mask
    mov       byte [kb_irq_enabled], 0
    mov       eax, 1
    call      irq_unregister
    call      keyboard_irq_flush
.out:
    popfd     
    pop       eax
    ret       


    ; ---------------------------------------------------------------------
    ;  Data
    ; ---------------------------------------------------------------------
    kb_shift        db 0
    kb_ctrl         db 0
    kb_caps         db 0
    kb_extended     db 0

    kb_irq_enabled  db 0            ; 0 = poll port 0x60, 1 = IRQ1 ring buffer
    kb_head         db 0            ; ring buffer: next slot the IRQ writes
    kb_tail         db 0            ; ring buffer: next slot the reader takes
    kb_dropped      dd 0            ; scancodes lost to a full buffer
    kb_buffer       times KB_BUF_SIZE db 0

; US layout, scancode set 1, indices 0x00 .. 0x39
scancode_lower:
    db        0, 27                                   ; 00 --, 01 Esc
    db        '1', '2', '3', '4', '5', '6', '7', '8', '9', '0'
    db        '-', '=', 8, 9                          ; 0C-0F  - = Bksp Tab
    db        'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'
    db        '[', ']', 10, 0                         ; 1A-1D  [ ] Enter Ctrl
    db        'a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'
    db        ';', "'", '`', 0, '\'                   ; 27-2B  ; ' ` LShift backslash
    db        'z', 'x', 'c', 'v', 'b', 'n', 'm'
    db        ',', '.', '/', 0, '*', 0, ' '           ; 33-39  , . / RShift * Alt Space

    times     (($ - scancode_lower) - SC_TABLE_SIZE) db 0
    times     (SC_TABLE_SIZE - ($ - scancode_lower)) db 0

scancode_upper:
    db        0, 27
    db        '!', '@', '#', '$', '%', '^', '&', '*', '(', ')'
    db        '_', '+', 8, 9
    db        'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'
    db        '{', '}', 10, 0
    db        'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'
    db        ':', '"', '~', 0, '|'
    db        'Z', 'X', 'C', 'V', 'B', 'N', 'M'
    db        '<', '>', '?', 0, '*', 0, ' '

    ; Build-time check: both tables must be exactly SC_TABLE_SIZE bytes.
    ; (A negative `times` count is an assembler error.)
    times     (($ - scancode_upper) - SC_TABLE_SIZE) db 0
    times     (SC_TABLE_SIZE - ($ - scancode_upper)) db 0