bits 16
org 0x8000

start:
    xor ax, ax
    mov ds, ax
    mov si, msg

print:
    lodsb
    or al, al
    jz halt

    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp print

halt:
    cli
    hlt
    jmp halt

msg: db "Hello from Stage 2!", 13, 10, 0
