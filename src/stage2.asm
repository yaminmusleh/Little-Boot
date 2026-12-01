bits 16
org 0x8000

start:
    cli
    xor ax, ax
    mov ds, ax
    mov ss, ax
    mov sp, 0x7C00
    sti

    call clearscreen

    mov si, msg
    call print

keyloop:
    xor ah, ah
    int 0x16

    cmp al, 0x1B ; ESC
    je halt

    cmp al, 0x0D ; Enter
    je newline

    cmp al, 0x00 ; Ignore special keys
    je keyloop

    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp keyloop

newline:
    mov ah, 0x0E
    mov al, 0x0D
    mov bx, 0x0007
    int 0x10

    mov al, 0x0A
    int 0x10
    jmp keyloop

clearscreen:
    mov ah, 0x07
    mov al, 0x00
    mov bh, 0x07
    mov cx, 0x0000
    mov dx, 0x184F
    int 0x10

    mov ah, 0x02
    mov bh, 0x00
    mov dx, 0x0000
    int 0x10
    ret

print:
    lodsb
    or al, al
    jz print_done

    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp print

print_done:
    ret

halt:
    cli
    hlt
    jmp halt

msg: db "Welcome to Little Boot!", 13, 10
     db "Type something (ESC to quit): ", 0