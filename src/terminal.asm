    bits   32

VGA_MEMORY      equ 0xB8000
VGA_WIDTH       equ 80
VGA_HEIGHT      equ 25
ROW_BYTES       equ VGA_WIDTH * 2

TITLE_ROW       equ 0
STATUS_ROW      equ VGA_HEIGHT - 1
SCROLL_TOP      equ 1
SCROLL_BOTTOM   equ VGA_HEIGHT - 2

; Colour attributes: (background << 4) | foreground.
; Blinking is disabled in terminal_load_palette, so all 16 colours
; are usable as backgrounds too.
C_DEFAULT       equ 0x07        ; light grey on black
C_DIM           equ 0x08        ; dark grey
C_BLUE          equ 0x09
C_GREEN         equ 0x0A
C_ACCENT        equ 0x0B        ; light cyan
C_ERR           equ 0x0C        ; light red
C_PINK          equ 0x0D
C_WARN          equ 0x0E        ; yellow
C_WHITE         equ 0x0F
C_TITLE         equ 0x1F        ; white on blue
C_TITLE_NAME    equ 0x1E        ; yellow on blue
C_TITLE_DECO    equ 0x1B        ; cyan on blue
C_STATUS        equ 0x70        ; black on light grey

; Code page 437 glyphs
CH_SHADE1       equ 0xB0        ; light shade
CH_SHADE2       equ 0xB1        ; medium shade
CH_SHADE3       equ 0xB2        ; dark shade
CH_VLINE        equ 0xB3        ; single vertical line
CH_HLINE        equ 0xC4        ; single horizontal line
CH_BOX_V        equ 0xBA        ; double vertical
CH_BOX_TR       equ 0xBB
CH_BOX_BR       equ 0xBC
CH_BOX_BL       equ 0xC8
CH_BOX_TL       equ 0xC9
CH_BOX_H        equ 0xCD        ; double horizontal
CH_BLOCK        equ 0xDB        ; full block
CH_ARROW        equ 0xAF        ; >>
CH_UP           equ 0x18        ; up arrow


; ---------------------------------------------------------------------
; terminal_init - set up palette, cursor, and draw the empty screen
; ---------------------------------------------------------------------
terminal_init:
    pushad

    mov    byte [terminal_color], C_DEFAULT
    mov    byte [terminal_default], C_DEFAULT

    call   terminal_load_palette
    call   terminal_set_cursor_shape
    call   clear_screen

    popad  
    ret    


; ---------------------------------------------------------------------
; terminal_load_palette
;   - maps attribute colours 0-15 straight onto DAC entries 0-15
;   - disables the blink bit (gives 16 background colours)
;   - loads a custom 16-colour palette into the DAC
; ---------------------------------------------------------------------
terminal_load_palette:
    pushad

    mov    dx, 0x3DA               ; reading this resets the AC flip-flop
    in     al, dx

    mov    dx, 0x3C0               ; attribute controller
    xor    ecx, ecx
.ac_palette:
    mov    al, cl                  ; index (video blanked while PAS = 0)
    out    dx, al
    out    dx, al                  ; data: palette register i -> DAC i
    inc    ecx
    cmp    ecx, 16
    jb     .ac_palette

    mov    al, 0x30                ; mode control register, PAS = 1
    out    dx, al
    inc    dx                      ; 0x3C1 = read port
    in     al, dx
    dec    dx
    and    al, 0xF7                ; bit 3 = blink -> off
    out    dx, al

    mov    dx, 0x3C8               ; DAC write index
    xor    al, al
    out    dx, al
    inc    dx                      ; 0x3C9 = DAC data (R, G, B, 6 bits each)
    mov    esi, vga_palette
    mov    ecx, 16 * 3
    cld    
.dac:
    lodsb  
    out    dx, al
    loop   .dac

    popad  
    ret    


; ---------------------------------------------------------------------
; terminal_set_cursor_shape - thin underline cursor
; ---------------------------------------------------------------------
terminal_set_cursor_shape:
    pushad

    mov    dx, 0x3D4
    mov    al, 0x0A                ; cursor start scanline
    out    dx, al
    inc    dx
    mov    al, 13
    out    dx, al

    dec    dx
    mov    al, 0x0B                ; cursor end scanline
    out    dx, al
    inc    dx
    mov    al, 15
    out    dx, al

    popad  
    ret    


; ---------------------------------------------------------------------
; clear_screen - wipe everything, redraw the bars, home the cursor
; ---------------------------------------------------------------------
clear_screen:
    pushad

    cld    
    mov    edi, VGA_MEMORY
    mov    ecx, VGA_WIDTH * VGA_HEIGHT
    mov    ax, 0x0720
    rep    stosw

    call   draw_chrome

    mov    dword [terminal_row], SCROLL_TOP
    mov    dword [terminal_column], 0
    call   terminal_update_cursor

    popad  
    ret    


; ---------------------------------------------------------------------
; draw_chrome - title bar and status bar
; ---------------------------------------------------------------------
draw_chrome:
    pushad

    ; ---- title bar ----
    mov    esi, title_bar
    mov    edi, VGA_MEMORY + TITLE_ROW * ROW_BYTES
    mov    ah, C_TITLE
    call   draw_bar

    mov    al, C_TITLE_DECO        ; decorative shades
    mov    edi, VGA_MEMORY + TITLE_ROW * ROW_BYTES + 1 * 2
    mov    ecx, 3
    call   paint_attr
    mov    edi, VGA_MEMORY + TITLE_ROW * ROW_BYTES + 17 * 2
    mov    ecx, 3
    call   paint_attr

    mov    al, C_TITLE_NAME        ; "LITTLE BOOT"
    mov    edi, VGA_MEMORY + TITLE_ROW * ROW_BYTES + 5 * 2
    mov    ecx, 11
    call   paint_attr

    ; ---- status bar ----
    mov    esi, status_bar
    mov    edi, VGA_MEMORY + STATUS_ROW * ROW_BYTES
    mov    ah, C_STATUS
    call   draw_bar

    popad  
    ret    


; ---------------------------------------------------------------------
; draw_bar - copy an 80-character string to a screen row
;   ESI = 80 characters, EDI = VGA address of row start, AH = attribute
; ---------------------------------------------------------------------
draw_bar:
    pushad
    mov    ecx, VGA_WIDTH
.copy:
    lodsb  
    mov    [edi], ax
    add    edi, 2
    loop   .copy
    popad  
    ret    


; ---------------------------------------------------------------------
; paint_attr - recolour cells without touching the characters
;   EDI = VGA address of first cell, ECX = count, AL = attribute
; ---------------------------------------------------------------------
paint_attr:
    push   edi
    push   ecx
.l:
    mov    [edi + 1], al
    add    edi, 2
    loop   .l
    pop    ecx
    pop    edi
    ret    


; ---------------------------------------------------------------------
; terminal_set_color - AL = new attribute for subsequent output
; ---------------------------------------------------------------------
terminal_set_color:
    mov    [terminal_color], al
    ret    


; ---------------------------------------------------------------------
; print_char - AL = character (handles \n \r \b \t, wraps, scrolls)
; ---------------------------------------------------------------------
print_char:
    pushad

    cmp    al, 10
    je     .newline
    cmp    al, 13
    je     .carriage_return
    cmp    al, 8
    je     .backspace
    cmp    al, 9
    je     .tab

    ; ---- ordinary character ----
    mov    ebx, [terminal_row]
    imul   ebx, VGA_WIDTH
    add    ebx, [terminal_column]
    mov    ah, [terminal_color]
    mov    [VGA_MEMORY + ebx * 2], ax

    inc    dword [terminal_column]
    cmp    dword [terminal_column], VGA_WIDTH
    jl     .update
; line full: fall through and wrap

.newline:
    mov    dword [terminal_column], 0
    inc    dword [terminal_row]
    cmp    dword [terminal_row], SCROLL_BOTTOM + 1
    jl     .update
    call   terminal_scroll
    jmp    .update

.carriage_return:
    mov    dword [terminal_column], 0
    jmp    .update

.backspace:
    cmp    dword [terminal_column], 0
    je     .update
    dec    dword [terminal_column]
    mov    ebx, [terminal_row]
    imul   ebx, VGA_WIDTH
    add    ebx, [terminal_column]
    mov    al, ' '
    mov    ah, [terminal_color]
    mov    [VGA_MEMORY + ebx * 2], ax
    jmp    .update

.tab:
    ; advance to next multiple of 4
    mov    ecx, [terminal_column]
    and    ecx, 3
    neg    ecx
    add    ecx, 4
.tab_loop:
    mov    al, ' '
    call   print_char
    loop   .tab_loop

.update:
    call   terminal_update_cursor
    popad  
    ret    


; ---------------------------------------------------------------------
; terminal_scroll - scroll rows SCROLL_TOP..SCROLL_BOTTOM up by one
; ---------------------------------------------------------------------
terminal_scroll:
    pushad
    cld    

    mov    esi, VGA_MEMORY + (SCROLL_TOP + 1) * ROW_BYTES
    mov    edi, VGA_MEMORY + SCROLL_TOP * ROW_BYTES
    mov    ecx, VGA_WIDTH * (SCROLL_BOTTOM - SCROLL_TOP)
    rep    movsw

    mov    edi, VGA_MEMORY + SCROLL_BOTTOM * ROW_BYTES
    mov    ecx, VGA_WIDTH
    mov    ax, 0x0720
    rep    stosw

    mov    dword [terminal_row], SCROLL_BOTTOM

    popad  
    ret    


; ---------------------------------------------------------------------
; terminal_update_cursor - move the hardware cursor to row/column
; ---------------------------------------------------------------------
terminal_update_cursor:
    pushad

    mov    ebx, [terminal_row]
    imul   ebx, VGA_WIDTH
    add    ebx, [terminal_column]

    mov    dx, 0x3D4
    mov    al, 0x0F                ; cursor location low
    out    dx, al
    inc    dx
    mov    al, bl
    out    dx, al

    dec    dx
    mov    al, 0x0E                ; cursor location high
    out    dx, al
    inc    dx
    mov    al, bh
    out    dx, al

    popad  
    ret    


; ---------------------------------------------------------------------
; print - ESI = NUL-terminated string
; ---------------------------------------------------------------------
print:
    pushad
.next:
    lodsb  
    test   al, al
    jz     .done
    call   print_char
    jmp    .next
.done:
    popad  
    ret    


; ---------------------------------------------------------------------
; print_color - ESI = string, BL = attribute (previous colour restored)
; ---------------------------------------------------------------------
print_color:
    push   eax
    mov    al, [terminal_color]
    push   eax
    mov    [terminal_color], bl
    call   print
    pop    eax
    mov    [terminal_color], al
    pop    eax
    ret    


; ---------------------------------------------------------------------
; print_newline
; ---------------------------------------------------------------------
print_newline:
    push   eax
    mov    al, 10
    call   print_char
    pop    eax
    ret    


; ---------------------------------------------------------------------
; print_repeat - AL = character, ECX = count
; ---------------------------------------------------------------------
print_repeat:
    pushad
    test   ecx, ecx
    jz     .done
.l:
    call   print_char
    loop   .l
.done:
    popad  
    ret    


; ---------------------------------------------------------------------
; pad_to_column - print spaces until the cursor reaches column ECX
; ---------------------------------------------------------------------
pad_to_column:
    push   eax
.l:
    cmp    [terminal_column], ecx
    jae    .done
    mov    al, ' '
    call   print_char
    jmp    .l
.done:
    pop    eax
    ret    


; ---------------------------------------------------------------------
; print_hex - EAX = value, printed as 8 hex digits
; ---------------------------------------------------------------------
print_hex:
    pushad
    mov    ebx, eax
    mov    ecx, 8
.loop:
    rol    ebx, 4
    mov    eax, ebx
    and    eax, 0x0F
    cmp    al, 9
    jbe    .digit
    add    al, 'A' - 10
    jmp    .out
.digit:
    add    al, '0'
.out:
    call   print_char
    loop   .loop
    popad  
    ret    


; ---------------------------------------------------------------------
; print_dec - EAX = unsigned value, printed in decimal
; ---------------------------------------------------------------------
print_dec:
    pushad
    mov    ebx, 10
    xor    ecx, ecx
.convert:
    xor    edx, edx
    div    ebx
    push   edx
    inc    ecx
    test   eax, eax
    jnz    .convert
.digits:
    pop    eax
    add    al, '0'
    call   print_char
    loop   .digits
    popad  
    ret    


; ---------------------------------------------------------------------
; print_2d - EAX (0-99) printed as exactly two decimal digits
; ---------------------------------------------------------------------
print_2d:
    pushad
    xor    edx, edx
    mov    ebx, 10
    div    ebx
    push   edx
    add    al, '0'
    call   print_char
    pop    eax
    add    al, '0'
    call   print_char
    popad  
    ret    


; =====================================================================
;  Static data
; =====================================================================

    %define TITLE_RIGHT  'v0.2 '
    %strlen TITLE_RIGHT_LEN TITLE_RIGHT
    %define STATUS_RIGHT "'help' for commands "
    %strlen STATUS_RIGHT_LEN STATUS_RIGHT

; Title bar: exactly 80 characters
title_bar:
    db     ' ', CH_SHADE1, CH_SHADE2, CH_SHADE3, ' '
    db     'LITTLE BOOT'
    db     ' ', CH_SHADE3, CH_SHADE2, CH_SHADE1, ' '
    db     CH_VLINE, ' 32-bit protected mode terminal'
    times  80 - TITLE_RIGHT_LEN - ($ - title_bar) db ' '
    db     TITLE_RIGHT

; Status bar: exactly 80 characters
status_bar:
    db     ' Ctrl+L clear ', CH_VLINE, ' Ctrl+U kill ', CH_VLINE
    db     ' ', CH_UP, ' history ', CH_VLINE, ' Ctrl+C cancel'
    times  80 - STATUS_RIGHT_LEN - ($ - status_bar) db ' '
    db     STATUS_RIGHT

; 16-colour palette (6-bit R, G, B per entry)
vga_palette:
    db     6,  6,  9      ; 0  black/bg       #1a1b26
    db     15, 22, 40      ; 1  blue           #3d59a1
    db     23, 35, 18      ; 2  green          #5d8f4a
    db     10, 39, 47      ; 3  cyan           #2a9fbc
    db     48, 17, 23      ; 4  red            #c0475f
    db     38, 27, 52      ; 5  magenta        #9a6fd0
    db     46, 33, 18      ; 6  brown          #b8864b
    db     42, 44, 53      ; 7  light grey     #a9b1d6
    db     21, 23, 34      ; 8  dark grey      #565f89
    db     30, 40, 61      ; 9  light blue     #7aa2f7
    db     39, 51, 26      ; A  light green    #9ece6a
    db     31, 51, 63      ; B  light cyan     #7dcfff
    db     61, 29, 35      ; C  light red      #f7768e
    db     46, 38, 61      ; D  light magenta  #bb9af7
    db     56, 43, 26      ; E  yellow         #e0af68
    db     48, 50, 61      ; F  white          #c0caf5

    ; Terminal state
    terminal_row        dd 0
    terminal_column     dd 0
    terminal_color      db C_DEFAULT
    terminal_default    db C_DEFAULT