bits 16

mov ax, 0x07C0 ; the data segment is at 0x07C0
mov ds, ax ; load the data segment register with the data segment address

mov ax, 0x07E0 ; the stack segment is at 0x07E0
mov ss, ax ; load the stack segment with register ax
mov sp, 0x2000

call clearscreen ; clear the screen

push 0x0000
call movecursor ; move the cursor to the top left corner of the screen
add sp, 2 ; stack pointer value is restored after the call to movecursor --> the 2 is 0x2000

push msg ; the message we want to print is pushed onto the stack
call print
add sp, 2 ; stack pointer value is restored after the call to print 

keyloop:
    mov ah, 0x00
    int 0x16                 ; wait for keypress

    cmp al, 0x1B
    je halt                  ; ESC quits

    cmp al, 0x0D
    je newline               ; Enter gets special handling

    cmp al, 0x00
    je keyloop               ; ignore extended keys

    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10                 ; echo character
    jmp keyloop

newline:
    mov ah, 0x0E
    mov al, 0x0D
    mov bx, 0x0007
    int 0x10                 ; carriage return

    mov al, 0x0A
    int 0x10                 ; line feed
    jmp keyloop

halt:
    cli
    hlt

clearscreen:
    push bp
    mov bp, sp
    pusha

    mov ah, 0x07
    mov al, 0x00
    mov bh, 0x07
    mov cx, 0x00
    mov dh, 0x18
    mov dl, 0x4f
    int 0x10

    popa
    mov sp, bp
    pop bp
    ret

movecursor:
    push bp
    mov bp, sp
    pusha

    mov dx, [bp+4]
    mov ah, 0x02
    mov bh, 0x00
    int 0x10

    popa
    mov sp, bp
    pop bp
    ret

print:
    push bp
    mov bp, sp
    pusha

    mov si, [bp+4]
    mov bh, 0x00
    mov bl, 0x07 ; because we want to print in white color on black background
    mov ah, 0x0E

.char:
    mov al, [si]
    add si, 1
    or al, al ; check if the character is null terminator
    je .return

    int 0x10
    jmp .char

.return:
    popa
    mov sp, bp
    pop bp
    ret

msg: db "Welcome to my Ubuntu bootloader!", 13, 10
     db "Type something (ESC to quit): ", 0

times 510-($-$$) db 0
dw 0xAA55
