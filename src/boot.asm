bits 16
org 0x7C00

%include "build/stage2_size.inc"

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax

    mov ss, ax
    mov sp, 0x7C00
    sti ; Enable interrupts

    mov [boot_drive], dl ; Saves the BIOS drive number

    ; Load 8 sectors starting with Stage 2 (sector 2) into 0x8000
    mov ah, 0x02 ; 	BIOS disk read function
    mov al, STAGE2_SECTORS ; Read eight sectors
    mov ch, 0
    mov cl, 2 ; start reading sector 2 first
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
    lodsb ; Load byte at DS:SI into AL and increment SI, its equivalent to mov al, [si] and inc si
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

; what is happening now is it does (size + 511) / 512 to calculate the number of sectors to read, 
; and then it reads that many sectors from the disk into memory at 0x8000. 
; If there is an error during the disk read, it jumps to the disk_error label, 
; which prints an error message and halts the system. If the read is successful, it jumps to the start of Stage 2 code at 0x8000.