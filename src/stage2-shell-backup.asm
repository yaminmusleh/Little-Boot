    bits  16
    org   0x8000

start:
    cli   
    xor   ax, ax
    mov   ds, ax
    mov   ss, ax
    mov   sp, 0x7C00
    sti   

    call  clear_screen

    mov   si, welcome
    call  print

prompt:
    mov   si, prompt_msg
    call  print

    mov   byte [length], 0

keyloop:
    xor   ah, ah
    int   0x16

    cmp   al, 0x1B
    je    halt

    cmp   al, 0x0D
    je    enter_key

    cmp   al, 0x08
    je    backspace

    cmp   al, 0
    je    keyloop

    cmp   byte [length], 63
    jae   keyloop

    ; Save character in buffer
    xor   bx, bx
    mov   bl, [length]
    mov   [buffer + bx], al
    inc   byte [length]

    ; Display character
    mov   ah, 0x0E
    mov   bx, 0x0007
    int   0x10

    jmp   keyloop

backspace:
    cmp   byte [length], 0
    je    keyloop

    dec   byte [length]

    ; Move cursor backwards, erase, move backwards again
    mov   ah, 0x0E
    mov   al, 0x08
    mov   bx, 0x0007
    int   0x10

    mov   al, ' '
    int   0x10

    mov   al, 0x08
    int   0x10

    jmp   keyloop

enter_key:
    ; Null-terminate input
    xor   bx, bx
    mov   bl, [length]
    mov   byte [buffer + bx], 0

    call  newline

    call  execute_command

    jmp   prompt

execute_command:
    ; help
    mov   si, buffer
    mov   di, cmd_help
    call  strcmp
    jnc   do_help

    ; clear
    mov   si, buffer
    mov   di, cmd_clear
    call  strcmp
    jnc   do_clear

    ; echo prefix check
    mov   si, buffer
    mov   di, cmd_echo
    call  prefix_match
    jnc   do_echo

    ; Empty command
    cmp   byte [buffer], 0
    je    command_done

    ; Unknown command
    mov   si, unknown_msg
    call  print
    jmp   command_done

do_help:
    mov   si, help_msg
    call  print
    jmp   command_done

do_clear:
    call  clear_screen
    jmp   command_done

do_echo:
    mov   si, buffer + 5
    call  print
    call  newline
    jmp   command_done

command_done:
    ret   

; Compare two null-terminated strings DS:SI and DS:DI
; Carry clear = equal
; Carry set = different
strcmp:
.compare:
    mov   al, [si]
    cmp   al, [di]
    jne   .different

    cmp   al, 0
    je    .equal

    inc   si
    inc   di
    jmp   .compare

.equal:
    clc   
    ret   

.different:
    stc   
    ret   

; Compare prefix DS:DI against string DS:SI
; Carry clear = prefix matches
; Carry set = doesn't match
prefix_match:
.compare:
    mov   al, [di]
    cmp   al, 0
    je    .matched

    cmp   al, [si]
    jne   .not_matched

    inc   si
    inc   di
    jmp   .compare

.matched:
    clc   
    ret   

.not_matched:
    stc   
    ret   


; Print null-terminated string at DS:SI
print:
    lodsb
    or    al, al
    jz    print_done

    mov   ah, 0x0E
    mov   bx, 0x0007
    int   0x10
    jmp   print

print_done:
    ret   

newline:
    mov   ah, 0x0E
    mov   al, 0x0D
    mov   bx, 0x0007
    int   0x10

    mov   al, 0x0A
    int   0x10
    ret   

clear_screen:
    mov   ah, 0x07
    mov   al, 0
    mov   bh, 0x07
    mov   cx, 0
    mov   dx, 0x184F
    int   0x10

    mov   ah, 0x02
    mov   bh, 0
    mov   dx, 0
    int   0x10
    ret   

halt:
    cli   
    hlt   
    jmp   halt

welcome:
    db    "Little Boot Shell", 13, 10
    db    "Type help for commands. ESC to halt.", 13, 10, 0

prompt_msg:
    db    "> ", 0

help_msg:
    db    "Commands:", 13, 10
    db    "  help - show commands", 13, 10
    db    "  clear - clear screen", 13, 10
    db    "  echo  - print text", 13, 10, 0

unknown_msg:
    db    "Unknown command. Type help.", 13, 10, 0

cmd_help:
    db    "help", 0

cmd_clear:
    db    "clear", 0

cmd_echo:
    db    "echo ", 0

length:
    db    0

buffer:
    times 64 db 0