bits 16
org 0x7C00

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax

    mov ss, ax
    mov sp, 0x7C00
    sti

    mov [boot_drive], dl ; Saves the BIOS drive number

    ; Read Stage 2 (sector 2) into 0x8000
    mov ah, 0x02 ; 	BIOS disk read function
    mov al, 1 ; Read one sector
    mov ch, 0
    mov cl, 2 ; Read sector 2
    mov dh, 0
    mov dl, [boot_drive]
    mov bx, 0x8000 ; Destination memory offset
    int 0x13

    jc disk_error ; Jumps if BIOS reports an error

    ; Jump to Stage 2
    jmp 0x0000:0x8000 ; Transfers execution to Stage 2

disk_error:
    mov si, error_msg

print_error:
    lodsb
    or al, al
    jz halt

    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp print_error

halt:
    cli
    hlt
    jmp halt

boot_drive: db 0
error_msg: db "Disk read error!", 0

times 510-($-$$) db 0
dw 0xAA55