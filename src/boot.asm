    bits    16
    org     0x7C00

%include "build/stage2_size.inc"

start:
    cli     
    xor     ax, ax
    mov     ds, ax
    mov     es, ax
    mov     ss, ax
    mov     sp, 0x7C00
    cld     
    sti     

    mov     [boot_drive], dl

    ; Get disk geometry from BIOS
    mov     ah, 0x08
    mov     dl, [boot_drive]
    int     0x13
    jc      disk_error

    and     cl, 0x3F
    mov     [sectors_per_track], cl
    mov     [max_head], dh

    ; Initialize loader variables
    mov     word [remaining], STAGE2_SECTORS
    mov     word [destination], 0x8000

    mov     byte [current_sector], 2
    mov     byte [current_head], 0
    mov     byte [current_cylinder], 0

read_next:
    mov     byte [retries], 3

read_attempt:
    ; Read one sector into ES:BX
    xor     ax, ax
    mov     es, ax
    mov     bx, [destination]

    mov     ah, 0x02
    mov     al, 1
    mov     ch, [current_cylinder]
    mov     cl, [current_sector]
    mov     dh, [current_head]
    mov     dl, [boot_drive]

    int     0x13
    jnc     read_success

    ; Retry after resetting the disk
    dec     byte [retries]
    jz      disk_error

    xor     ax, ax
    mov     dl, [boot_drive]
    int     0x13
    jmp     read_attempt

read_success:
    ; Advance destination by 512 bytes
    add     word [destination], 512

    ; One fewer sector remains
    dec     word [remaining]
    jz      stage2_loaded

    ; Advance sector number
    inc     byte [current_sector]
    mov     al, [current_sector]
    cmp     al, [sectors_per_track]
    jbe     read_next

    ; Move to next head
    mov     byte [current_sector], 1
    inc     byte [current_head]

    mov     al, [current_head]
    cmp     al, [max_head]
    jbe     read_next

    ; Move to next cylinder
    mov     byte [current_head], 0
    inc     byte [current_cylinder]
    jmp     read_next

stage2_loaded:
    jmp     0x0000:0x8000

disk_error:
    mov     si, error_msg
    call    print

halt:
    cli     
    hlt     
    jmp     halt

print:
    lodsb   
    or      al, al
    jz      print_done

    mov     ah, 0x0E
    mov     bx, 0x0007
    int     0x10
    jmp     print

print_done:
    ret     

boot_drive:
    db      0
sectors_per_track:
    db      0
max_head:
    db      0
current_sector:
    db      0
current_head:
    db      0
current_cylinder:
    db      0
retries:
    db      0

remaining:
    dw      0
destination:
    dw      0

error_msg:
    db      "Disk loading failed!", 0

    times   510-($-$$) db 0
    dw      0xAA55