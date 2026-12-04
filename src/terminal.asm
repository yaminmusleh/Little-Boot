    bits   32

VGA_MEMORY equ 0xB8000
VGA_WIDTH equ 80
VGA_HEIGHT equ 25
VGA_COLOR equ 0x0F

;----------------------------
; Terminal initialization
;----------------------------

terminal_init:
    mov    dword [terminal_row], 0
    mov    dword [terminal_column], 0

    call   clear_screen
    popad  
    ret    

; ----------------------------
; Clear the screen
; ----------------------------

clear_screen:
    pushad
    mov    edi, VGA_MEMORY
    mov    ecx, VGA_WIDTH * VGA_HEIGHT
    mov    ax, VGA_COLOR << 8 | ' ' ; Set color and space character

.clear:
    mov    word [edi], ax
    add    edi, 2
    loop   .clear

    mov    dword [terminal_row], 0
    mov    dword [terminal_column], 0

    call   terminal_update_cursor
    popad  
    ret    

; --------------------------------
; Print one character
; Input: AL = character
; --------------------------------

print_char:
    pushad

    cmp    al, 10
    je     .newline

    cmp    al, 13
    je     .carriage_return

    cmp    al, 8
    je     .backspace

    ; Calculate VGA memory offset
    mov    ebx, [terminal_row]
    imul   ebx, VGA_WIDTH
    add    ebx, [terminal_column]
    shl    ebx, 1

    mov    edi, VGA_MEMORY
    add    edi, ebx

    ; Character + attribute
    mov    ah, VGA_COLOR
    mov    [edi], ax

    inc    dword [terminal_column]

    cmp    dword [terminal_column], VGA_WIDTH
    jl     .update

    jmp    .newline


.newline:
    mov    dword [terminal_column], 0
    inc    dword [terminal_row]

    cmp    dword [terminal_row], VGA_HEIGHT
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
    shl    ebx, 1

    mov    edi, VGA_MEMORY
    add    edi, ebx
    mov    word [edi], 0x0720

.update:
    call   terminal_update_cursor

    popad  
    ret    


; --------------------------------
; Print null-terminated string
; Input: ESI = string address
; --------------------------------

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


; --------------------------------
; Newline
; --------------------------------

print_newline:
    mov    al, 10
    call   print_char
    ret    


; --------------------------------
; Scroll terminal upwards
; --------------------------------

terminal_scroll:
    pushad

    ; Copy rows 1-24 to rows 0-23
    mov    esi, VGA_MEMORY + (VGA_WIDTH * 2)
    mov    edi, VGA_MEMORY
    mov    ecx, VGA_WIDTH * (VGA_HEIGHT - 1)

    cld    
    rep    movsw

    ; Clear last row
    mov    edi, VGA_MEMORY + (VGA_WIDTH * (VGA_HEIGHT - 1) * 2)
    mov    ecx, VGA_WIDTH
    mov    ax, 0x0720

.clear_last:
    mov    word [edi], ax
    add    edi, 2
    loop   .clear_last

    mov    dword [terminal_row], VGA_HEIGHT - 1

    popad  
    ret    


; --------------------------------
; Update hardware cursor
; --------------------------------

terminal_update_cursor:
    pushad

    mov    eax, [terminal_row]
    imul   eax, VGA_WIDTH
    add    eax, [terminal_column]

    ; Send low cursor byte
    mov    dx, 0x3D4
    mov    al, 0x0F
    out    dx, al

    mov    dx, 0x3D5
    mov    eax, [terminal_row]
    imul   eax, VGA_WIDTH
    add    eax, [terminal_column]
    out    dx, al

    ; Send high cursor byte
    mov    dx, 0x3D4
    mov    al, 0x0E
    out    dx, al

    mov    dx, 0x3D5
    mov    eax, [terminal_row]
    imul   eax, VGA_WIDTH
    add    eax, [terminal_column]
    shr    eax, 8
    out    dx, al

    popad  
    ret    


; --------------------------------
; Print 32-bit hexadecimal
; Input: EAX = value
; --------------------------------

print_hex:
    pushad

    mov    ebx, eax
    mov    ecx, 8

.hex_loop:
    rol    ebx, 4
    mov    eax, ebx
    and    eax, 0x0F

    cmp    al, 9
    jbe    .digit

    add    al, 55
    jmp    .output

.digit:
    add    al, '0'

.output:
    call   print_char

    loop   .hex_loop

    popad  
    ret    


; --------------------------------
; Print unsigned decimal
; Input: EAX = value
; --------------------------------

print_dec:
    pushad

    mov    ebx, 10
    xor    ecx, ecx

    test   eax, eax
    jnz    .convert

    mov    al, '0'
    call   print_char
    jmp    .done

.convert:
    xor    edx, edx
    div    ebx

    push   edx
    inc    ecx

    test   eax, eax
    jnz    .convert

.print_digits:
    pop    eax
    add    al, '0'
    call   print_char
    loop   .print_digits

.done:
    popad  
    ret    

; --------------------------------
; Terminal state
; --------------------------------

    terminal_row    dd 0
    terminal_column dd 0