    bits  32

KEY_UP          equ 0x81
KEY_DOWN        equ 0x82

SC_LSHIFT       equ 0x2A
SC_RSHIFT       equ 0x36
SC_CTRL         equ 0x1D
SC_CAPS         equ 0x3A
SC_TABLE_SIZE   equ 58          ; scancodes 0x00 .. 0x39


keyboard_get_key:
    push  ebx
    push  edx

.wait:
    pause
    in    al, 0x64                ; status register
    test  al, 1                   ; output buffer full?
    jz    .wait
    mov   ah, al
    in    al, 0x60                ; always read, even if we ignore it
    test  ah, 0x20                ; bit 5 = byte came from the mouse port
    jnz   .wait

    cmp   al, 0xE0                ; extended-key prefix
    jne   .not_prefix
    mov   byte [kb_extended], 1
    jmp   .wait

.not_prefix:
    mov   dl, [kb_extended]       ; DL = was this byte extended?
    mov   byte [kb_extended], 0

    test  al, 0x80                ; bit 7 set = key release
    jnz   .release

    ; ---------------- key press ----------------
    test  dl, dl
    jnz   .extended_press

    cmp   al, SC_LSHIFT
    je    .shift_down
    cmp   al, SC_RSHIFT
    je    .shift_down
    cmp   al, SC_CTRL
    je    .ctrl_down
    cmp   al, SC_CAPS
    je    .caps_toggle

    cmp   al, SC_TABLE_SIZE
    jae   .wait                   ; F-keys, keypad, ... ignored

    movzx   ebx, al
    mov   al, [scancode_lower + ebx]
    test  al, al
    jz    .wait

    ; Ctrl + letter -> control code 1..26
    cmp   byte [kb_ctrl], 0
    je    .no_ctrl
    cmp   al, 'a'
    jb    .no_ctrl
    cmp   al, 'z'
    ja    .no_ctrl
    sub   al, 'a' - 1
    jmp   .done

.no_ctrl:
    cmp   al, 'a'
    jb    .not_letter
    cmp   al, 'z'
    ja    .not_letter
    mov   dl, [kb_shift]          ; letters: Shift XOR CapsLock
    xor   dl, [kb_caps]
    jz    .done
    mov   al, [scancode_upper + ebx]
    jmp   .done

.not_letter:
    cmp   byte [kb_shift], 0      ; digits/symbols: Shift only
    je    .done
    mov   al, [scancode_upper + ebx]
    jmp   .done

.extended_press:
    cmp   al, 0x48
    je    .key_up
    cmp   al, 0x50
    je    .key_down
    cmp   al, SC_CTRL             ; right Ctrl
    je    .ctrl_down
    jmp   .wait

.key_up:
    mov   al, KEY_UP
    jmp   .done
.key_down:
    mov   al, KEY_DOWN
    jmp   .done

.shift_down:
    mov   byte [kb_shift], 1
    jmp   .wait
.ctrl_down:
    mov   byte [kb_ctrl], 1
    jmp   .wait
.caps_toggle:
    xor   byte [kb_caps], 1
    jmp   .wait

; ---------------- key release ----------------
.release:
    and   al, 0x7F
    cmp   al, SC_LSHIFT
    je    .shift_up
    cmp   al, SC_RSHIFT
    je    .shift_up
    cmp   al, SC_CTRL
    je    .ctrl_up
    jmp   .wait
.shift_up:
    mov   byte [kb_shift], 0
    jmp   .wait
.ctrl_up:
    mov   byte [kb_ctrl], 0
    jmp   .wait

.done:
    pop   edx
    pop   ebx
    ret   


    ; ---------------------------------------------------------------------
    ;  Data
    ; ---------------------------------------------------------------------
    kb_shift        db 0
    kb_ctrl         db 0
    kb_caps         db 0
    kb_extended     db 0

; US layout, scancode set 1, indices 0x00 .. 0x39
scancode_lower:
    db    0, 27                                   ; 00 --, 01 Esc
    db    '1', '2', '3', '4', '5', '6', '7', '8', '9', '0'
    db    '-', '=', 8, 9                          ; 0C-0F  - = Bksp Tab
    db    'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'
    db    '[', ']', 10, 0                         ; 1A-1D  [ ] Enter Ctrl
    db    'a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'
    db    ';', "'", '`', 0, '\'                   ; 27-2B  ; ' ` LShift backslash
    db    'z', 'x', 'c', 'v', 'b', 'n', 'm'
    db    ',', '.', '/', 0, '*', 0, ' '           ; 33-39  , . / RShift * Alt Space

    times   (($ - scancode_lower) - SC_TABLE_SIZE) db 0
    times   (SC_TABLE_SIZE - ($ - scancode_lower)) db 0

scancode_upper:
    db    0, 27
    db    '!', '@', '#', '$', '%', '^', '&', '*', '(', ')'
    db    '_', '+', 8, 9
    db    'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'
    db    '{', '}', 10, 0
    db    'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'
    db    ':', '"', '~', 0, '|'
    db    'Z', 'X', 'C', 'V', 'B', 'N', 'M'
    db    '<', '>', '?', 0, '*', 0, ' '

    ; Build-time check: both tables must be exactly SC_TABLE_SIZE bytes.
    ; (A negative `times` count is an assembler error.)
    times   (($ - scancode_upper) - SC_TABLE_SIZE) db 0
    times   (SC_TABLE_SIZE - ($ - scancode_upper)) db 0