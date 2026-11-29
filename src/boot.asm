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

cli ; disable interrupts
hlt ; it halts the CPU until the next external interrupt is received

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
    mov bl, 0x00
    mov ah, 0x0E

.char:
    mov al, [si]
    add si, 1
    or al, 0
    je .return

    int 0x10
    jmp .char

.return:
    popa
    mov sp, bp
    pop bp
    ret

msg: db "Welcome to my bootloader!", 0

times 510-($-$$) db 0
dw 0xAA55
