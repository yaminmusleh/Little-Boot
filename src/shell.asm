; =====================================================================
;  shell.asm - the Little Boot interactive shell
; =====================================================================
    bits    32

INPUT_MAX       equ 64          ; longest command line we accept
BANNER_W        equ 52          ; inner width of the welcome box

; ---------------------------------------------------------------------
; shell_main - never returns
; ---------------------------------------------------------------------
shell_main:
    call    print_banner

.loop:
    call    print_prompt

    mov     al, C_WHITE             ; typed text is bright white
    call    terminal_set_color
    call    shell_readline

    mov     al, [terminal_default]  ; command output uses the default colour
    call    terminal_set_color
    call    shell_execute
    jmp     .loop


; ---------------------------------------------------------------------
; print_prompt - "littleboot >> "
; ---------------------------------------------------------------------
print_prompt:
    pushad
    mov     bl, C_ACCENT
    mov     esi, prompt_name
    call    print_color
    mov     bl, C_GREEN
    mov     esi, prompt_arrow
    call    print_color
    popad
    ret


; ---------------------------------------------------------------------
; print_banner - boxed welcome screen with a rainbow title
; ---------------------------------------------------------------------
print_banner:
    pushad
    call    print_newline

    mov     bl, C_ACCENT
    mov     esi, banner_top
    call    print_color

    ; --- title row ---
    mov     bl, C_ACCENT
    mov     esi, banner_left
    call    print_color
    mov     esi, banner_title
    call    print_rainbow
    mov     al, ' '
    mov     ecx, BANNER_W - 2 - (banner_title_end - banner_title)
    call    print_repeat
    mov     bl, C_ACCENT
    mov     esi, banner_right
    call    print_color

    ; --- tagline row ---
    mov     bl, C_ACCENT
    mov     esi, banner_left
    call    print_color
    mov     bl, C_DEFAULT
    mov     esi, banner_tagline
    call    print_color
    mov     al, ' '
    mov     ecx, BANNER_W - 2 - (banner_tagline_end - banner_tagline)
    call    print_repeat
    mov     bl, C_ACCENT
    mov     esi, banner_right
    call    print_color

    ; --- palette strip row ---
    mov     bl, C_ACCENT
    mov     esi, banner_left
    call    print_color
    mov     edi, 1
.strip:
    mov     eax, edi                ; colour = loop counter
    call    terminal_set_color
    mov     al, CH_BLOCK
    mov     ecx, 3
    call    print_repeat
    inc     edi
    cmp     edi, 16
    jb      .strip
    mov     al, C_ACCENT
    call    terminal_set_color
    mov     al, ' '
    mov     ecx, BANNER_W - 2 - 15 * 3
    call    print_repeat
    mov     esi, banner_right
    call    print

    mov     bl, C_ACCENT
    mov     esi, banner_bottom
    call    print_color

    call    print_newline
    mov     bl, C_DIM
    mov     esi, banner_hint
    call    print_color
    call    print_newline

    mov     al, [terminal_default]
    call    terminal_set_color
    popad
    ret


; ---------------------------------------------------------------------
; print_rainbow - ESI = string, each non-space letter a new colour
; ---------------------------------------------------------------------
print_rainbow:
    pushad
    mov     dl, [terminal_color]    ; remember the current colour
    xor     ebx, ebx
.next:
    lodsb
    test    al, al
    jz      .done
    cmp     al, ' '
    je      .out
    mov     cl, [rainbow + ebx]
    mov     [terminal_color], cl
    inc     ebx
    cmp     ebx, RAINBOW_LEN
    jb      .out
    xor     ebx, ebx
.out:
    call    print_char
    jmp     .next
.done:
    mov     [terminal_color], dl
    popad
    ret


; ---------------------------------------------------------------------
; shell_readline - read one line into input_buf (NUL-terminated)
;   Enter       accept          Backspace   delete a character
;   Up arrow    last command    Down arrow  clear the line
;   Ctrl+U      clear the line  Ctrl+C      cancel
;   Ctrl+L      clear screen
; ---------------------------------------------------------------------
shell_readline:
    mov     dword [input_len], 0
    mov     byte [input_buf], 0

.key:
    call    keyboard_get_key

    cmp     al, 10
    je      .enter
    cmp     al, 8
    je      .backspace
    cmp     al, 3                   ; Ctrl+C
    je      .cancel
    cmp     al, 21                  ; Ctrl+U
    je      .kill
    cmp     al, 12                  ; Ctrl+L
    je      .clear
    cmp     al, KEY_UP
    je      .history
    cmp     al, KEY_DOWN
    je      .kill

    cmp     al, 32                  ; printable ASCII only
    jb      .key
    cmp     al, 126
    ja      .key

    mov     ecx, [input_len]
    cmp     ecx, INPUT_MAX
    jae     .key
    mov     [input_buf + ecx], al
    inc     ecx
    mov     [input_len], ecx
    mov     byte [input_buf + ecx], 0
    call    print_char
    jmp     .key

.backspace:
    mov     ecx, [input_len]
    test    ecx, ecx
    jz      .key
    dec     ecx
    mov     [input_len], ecx
    mov     byte [input_buf + ecx], 0
    mov     al, 8
    call    print_char
    jmp     .key

.kill:
    call    erase_input
    jmp     .key

.history:
    call    erase_input
    mov     esi, history_buf
    mov     edi, input_buf
    xor     ecx, ecx
.copy:
    lodsb
    stosb
    test    al, al
    jz      .copied
    inc     ecx
    jmp     .copy
.copied:
    mov     [input_len], ecx
    mov     esi, input_buf
    call    print
    jmp     .key

.cancel:
    mov     esi, caret_c
    call    print
    call    print_newline
    mov     dword [input_len], 0
    mov     byte [input_buf], 0
    ret

.clear:
    call    clear_screen
    mov     dword [input_len], 0
    mov     byte [input_buf], 0
    ret

.enter:
    call    print_newline
    cmp     dword [input_len], 0
    je      .ret
    mov     esi, input_buf          ; remember it for the Up arrow
    mov     edi, history_buf
.save:
    lodsb
    stosb
    test    al, al
    jnz     .save
.ret:
    ret


; erase_input - wipe the typed text from the screen and the buffer
erase_input:
    push    eax
    push    ecx
    mov     ecx, [input_len]
    test    ecx, ecx
    jz      .done
.l:
    mov     al, 8
    call    print_char
    loop    .l
.done:
    mov     dword [input_len], 0
    mov     byte [input_buf], 0
    pop     ecx
    pop     eax
    ret


; ---------------------------------------------------------------------
; shell_execute - split input_buf into command + argument and dispatch
; ---------------------------------------------------------------------
shell_execute:
    pushad

    mov     esi, input_buf
    call    skip_spaces
    cmp     byte [esi], 0
    je      .done                   ; empty line
    mov     [cmd_start], esi

    mov     edi, esi                ; find the end of the first word
.find_end:
    mov     al, [edi]
    test    al, al
    jz      .no_args
    cmp     al, ' '
    je      .split
    cmp     al, 'A'                 ; commands are case-insensitive
    jb      .next_char
    cmp     al, 'Z'
    ja      .next_char
    or      byte [edi], 0x20
.next_char:
    inc     edi
    jmp     .find_end

.split:
    mov     byte [edi], 0           ; terminate the command word
    lea     esi, [edi + 1]
    call    skip_spaces
    mov     [arg_ptr], esi
    jmp     .lookup

.no_args:
    mov     [arg_ptr], edi          ; points at the NUL: empty argument

.lookup:
    mov     ebp, command_table
.search:
    mov     edi, [ebp]
    test    edi, edi
    jz      .unknown
    mov     esi, [cmd_start]
    call    strcmp
    je      .found
    add     ebp, 12
    jmp     .search

.found:
    call    [ebp + 4]
    jmp     .done

.unknown:
    mov     bl, C_ERR
    mov     esi, msg_not_found
    call    print_color
    mov     bl, C_WHITE
    mov     esi, [cmd_start]
    call    print_color
    call    print_newline
    mov     bl, C_DIM
    mov     esi, msg_try_help
    call    print_color
    call    print_newline

.done:
    popad
    ret


; skip_spaces - advance ESI past spaces
skip_spaces:
.l:
    cmp     byte [esi], ' '
    jne     .done
    inc     esi
    jmp     .l
.done:
    ret


; strcmp - compare NUL-terminated strings at ESI and EDI. ZF = equal.
strcmp:
    push    esi
    push    edi
    push    eax
.l:
    mov     al, [esi]
    cmp     al, [edi]
    jne     .done                   ; ZF clear
    test    al, al                  ; both ended? ZF set
    jz      .done
    inc     esi
    inc     edi
    jmp     .l
.done:
    pop     eax
    pop     edi
    pop     esi
    ret


; =====================================================================
;  Commands
; =====================================================================

cmd_help:
    pushad
    call    print_newline
    mov     bl, C_WARN
    mov     esi, help_title
    call    print_color

    mov     al, ' '
    mov     ecx, 2
    call    print_repeat
    mov     bl, C_DIM
    mov     al, CH_HLINE
    mov     ecx, 44
    mov     [terminal_color], bl
    call    print_repeat
    mov     al, [terminal_default]
    mov     [terminal_color], al
    call    print_newline

    mov     ebp, command_table
.row:
    mov     esi, [ebp]
    test    esi, esi
    jz      .done
    mov     al, ' '
    mov     ecx, 2
    call    print_repeat
    mov     bl, C_ACCENT
    call    print_color             ; command name
    mov     ecx, 12
    call    pad_to_column
    mov     esi, [ebp + 8]
    call    print                   ; description
    call    print_newline
    add     ebp, 12
    jmp     .row
.done:
    call    print_newline
    popad
    ret


cmd_clear:
    call    clear_screen
    ret


cmd_echo:
    pushad
    mov     al, ' '
    mov     ecx, 2
    call    print_repeat
    mov     esi, [arg_ptr]
    call    print
    call    print_newline
    popad
    ret


cmd_about:
    call    print_banner
    ret


cmd_info:
    pushad
    call    print_newline

    mov     esi, k_os
    call    info_key
    mov     esi, v_os
    call    info_value
    call    print_newline

    mov     esi, k_mode
    call    info_key
    mov     esi, v_mode
    call    info_value
    call    print_newline

    mov     esi, k_cpu
    call    info_key
    xor     eax, eax
    cpuid                           ; leaf 0: vendor in EBX, EDX, ECX
    mov     [cpu_vendor], ebx
    mov     [cpu_vendor + 4], edx
    mov     [cpu_vendor + 8], ecx
    mov     esi, cpu_vendor
    call    info_value
    call    print_newline

    mov     esi, k_mem
    call    info_key
    call    get_memory_kb
    shr     eax, 10                 ; KB -> MB
    mov     bl, C_WHITE
    mov     [terminal_color], bl
    call    print_dec
    mov     esi, v_mb
    call    info_value
    call    print_newline

    mov     esi, k_stage
    call    info_key
    mov     eax, stage2_end - STAGE2_ORG
    mov     bl, C_WHITE
    mov     [terminal_color], bl
    call    print_dec
    mov     esi, v_bytes
    call    info_value
    call    print_newline

    mov     esi, k_display
    call    info_key
    mov     esi, v_display
    call    info_value
    call    print_newline

    mov     esi, k_kernel
    call    info_key
    cmp     dword [boot_info + BI_KERNEL_READY], 0
    jne     .kernel_up
    mov     bl, C_ERR
    mov     esi, v_kernel_down
    call    print_color
    jmp     .kernel_done
.kernel_up:
    mov     esi, v_kernel_up
    call    info_value
.kernel_done:
    call    print_newline

    mov     esi, k_serial
    call    info_key
    cmp     dword [boot_info + BI_SERIAL_READY], 0
    jne     .serial_up
    mov     bl, C_DIM
    mov     esi, v_serial_none
    call    print_color
    jmp     .serial_done
.serial_up:
    mov     esi, v_serial_up
    call    info_value
.serial_done:
    call    print_newline

    mov     esi, k_symbols
    call    info_key
    cmp     dword [SYMTAB_BASE], 0x5953424C     ; 'LBSY'
    jne     .no_syms
    mov     bl, C_WHITE
    mov     [terminal_color], bl
    mov     eax, [SYMTAB_BASE + 4]
    call    print_dec
    mov     esi, v_syms
    call    info_value
    jmp     .syms_done
.no_syms:
    mov     bl, C_DIM
    mov     esi, v_serial_none
    call    print_color
.syms_done:
    call    print_newline

    call    print_newline
    mov     al, [terminal_default]
    call    terminal_set_color
    popad
    ret


; info_key   - ESI = label, printed in yellow and padded to column 14
; info_value - ESI = value, printed in white
info_key:
    push    ebx
    push    ecx
    mov     bl, C_WARN
    call    print_color
    mov     ecx, 14
    call    pad_to_column
    pop     ecx
    pop     ebx
    ret

info_value:
    push    ebx
    mov     bl, C_WHITE
    call    print_color
    pop     ebx
    ret


; get_memory_kb - returns EAX = installed RAM in KB (from CMOS)
get_memory_kb:
    push    ecx
    mov     al, 0x35
    call    cmos_read
    movzx   ecx, al
    shl     ecx, 8
    mov     al, 0x34
    call    cmos_read
    movzx   eax, al
    or      eax, ecx                ; RAM above 16 MB in 64 KB units
    jz      .small
    shl     eax, 6
    add     eax, 16384
    jmp     .done
.small:
    mov     al, 0x31
    call    cmos_read
    movzx   ecx, al
    shl     ecx, 8
    mov     al, 0x30
    call    cmos_read
    movzx   eax, al
    or      eax, ecx                ; KB between 1 MB and 16 MB
    add     eax, 1024
.done:
    pop     ecx
    ret


cmd_date:
    pushad
    call    print_newline

.wait_rtc:                          ; wait until the RTC isn't mid-update
    mov     al, 0x0A
    call    cmos_read
    test    al, 0x80
    jnz     .wait_rtc
    mov     al, 0x0B
    call    cmos_read
    and     al, 4                   ; bit 2 set = binary, clear = BCD
    mov     [rtc_binary], al

    mov     al, C_WHITE
    call    terminal_set_color
    mov     al, ' '
    mov     ecx, 2
    call    print_repeat

    mov     al, 0x32                ; century register
    call    rtc_get
    cmp     al, 19
    jb      .assume_20
    cmp     al, 21
    jbe     .century_ok
.assume_20:
    mov     al, 20
.century_ok:
    call    print_2d
    mov     al, 9                   ; year
    call    rtc_get
    call    print_2d
    mov     al, '-'
    call    print_char
    mov     al, 8                   ; month
    call    rtc_get
    call    print_2d
    mov     al, '-'
    call    print_char
    mov     al, 7                   ; day
    call    rtc_get
    call    print_2d

    mov     al, ' '
    mov     ecx, 2
    call    print_repeat

    mov     al, 4                   ; hours (24-hour mode assumed)
    call    rtc_get
    call    print_2d
    mov     al, ':'
    call    print_char
    mov     al, 2                   ; minutes
    call    rtc_get
    call    print_2d
    mov     al, ':'
    call    print_char
    mov     al, 0                   ; seconds
    call    rtc_get
    call    print_2d
    call    print_newline
    call    print_newline

    mov     al, [terminal_default]
    call    terminal_set_color
    popad
    ret


; cmos_read - AL = register, returns AL = value
cmos_read:
    out     0x70, al
    in      al, 0x71
    ret

; rtc_get - AL = RTC register, returns EAX = value as binary
rtc_get:
    push    ecx
    call    cmos_read
    movzx   eax, al
    test    byte [rtc_binary], 4
    jnz     .done
    movzx   ecx, al                 ; BCD -> binary
    shr     ecx, 4
    imul    ecx, ecx, 10
    and     eax, 0x0F
    add     eax, ecx
.done:
    pop     ecx
    ret


cmd_color:
    mov     esi, [arg_ptr]
    mov     al, [esi]
    cmp     al, '0'
    jb      .usage
    cmp     al, '9'
    jbe     .digit
    or      al, 0x20                ; lower-case
    cmp     al, 'a'
    jb      .usage
    cmp     al, 'f'
    ja      .usage
    sub     al, 'a' - 10
    jmp     .check
.digit:
    sub     al, '0'
.check:
    test    al, al                  ; black on black would be invisible
    jz      .usage
    mov     [terminal_default], al
    mov     [terminal_color], al
    ret
.usage:
    mov     bl, C_ERR
    mov     esi, msg_color_usage
    call    print_color
    ret


cmd_colors:
    pushad
    call    print_newline
    mov     al, ' '
    mov     ecx, 2
    call    print_repeat

    xor     edi, edi                ; --- backgrounds 0..F ---
.bg:
    mov     bl, C_WHITE             ; pick a readable text colour
    cmp     edi, 6
    jbe     .bg_text
    cmp     edi, 8
    je      .bg_text
    xor     bl, bl
.bg_text:
    mov     eax, edi
    shl     al, 4
    or      al, bl
    call    terminal_set_color
    mov     al, ' '
    call    print_char
    mov     eax, edi
    call    hex_digit
    call    print_char
    mov     al, ' '
    call    print_char
    inc     edi
    cmp     edi, 16
    jb      .bg

    mov     al, [terminal_default]
    call    terminal_set_color
    call    print_newline
    mov     al, ' '
    mov     ecx, 2
    call    print_repeat

    mov     edi, 1                  ; --- foregrounds 1..F ---
.fg:
    mov     eax, edi
    call    terminal_set_color
    mov     al, 'A'
    call    print_char
    mov     al, 'a'
    call    print_char
    mov     al, ' '
    call    print_char
    inc     edi
    cmp     edi, 16
    jb      .fg

    mov     al, [terminal_default]
    call    terminal_set_color
    call    print_newline
    mov     bl, C_DIM
    mov     esi, msg_colors_hint
    call    print_color
    call    print_newline
    popad
    ret

; hex_digit - EAX (0-15) -> AL = '0'..'F'
hex_digit:
    cmp     al, 10
    jb      .num
    add     al, 'A' - 10
    ret
.num:
    add     al, '0'
    ret


cmd_reboot:
    mov     bl, C_WARN
    mov     esi, msg_reboot
    call    print_color
.wait_ready:
    in      al, 0x64                ; wait for the controller input buffer
    test    al, 2
    jnz     .wait_ready
    mov     al, 0xFE                ; pulse the CPU reset line
    out     0x64, al
.hang:
    cli
    hlt
    jmp     .hang


cmd_halt:
    mov     bl, C_WARN
    mov     esi, msg_halt
    call    print_color
.hang:
    cli
    hlt
    jmp     .hang


; ---------------------------------------------------------------------
; cmd_crash - deliberately raise a CPU exception to test exceptions.asm
;   crash div   #DE  divide by zero
;   crash ud    #UD  invalid opcode (UD2)
;   crash gp    #GP  load a selector beyond the GDT limit
;   crash bp    #BP  INT3 (trap)
;   crash of    #OF  INTO with OF set (trap)
;   crash br    #BR  BOUND out of range
;   crash nm    #NM  FPU instruction with CR0.TS set
;   crash int   unexpected software interrupt (INT 0x80)
;   crash deep  #UD three assembly calls deep (backtrace demo)
;   crash cpp   #DE three C++ calls deep (frame-pointer backtrace demo)
;   crash df    #DF: corrupt the #GP gate, then raise a #GP (task-gate demo)
;   None of them returns (except 'crash cpp' when the C++ kernel is not up). EBX/ESI/EDI are loaded with recognisable
;   values first so the register dump can be checked by eye.
; ---------------------------------------------------------------------
cmd_crash:
    mov     esi, [arg_ptr]
    cmp     byte [esi], 0
    je      .usage
    mov     ebx, crash_table
.next:
    mov     edi, [ebx]
    test    edi, edi
    jz      .usage
    call    strcmp                  ; ESI = argument, EDI = name
    je      .go
    add     ebx, 8
    jmp     .next
.go:
    mov     eax, [ebx + 4]          ; handler, picked before we overwrite EBX
    mov     ebx, 0xCAFEBABE
    mov     esi, 0x0BADF00D
    mov     edi, 0xDEADBEEF
    jmp     eax                     ; never returns
.usage:
    mov     bl, C_ERR
    mov     esi, msg_crash_usage
    call    print_color
    ret

crash_div:
    xor     ecx, ecx
    mov     eax, 1
    xor     edx, edx
    div     ecx
crash_ud:
    ud2
crash_gp:
    mov     ax, 0x28                ; GDT has 3 entries; index 5 is out of range
    mov     ds, ax
crash_bp:
    int3
crash_of:
    mov     al, 0x7F
    add     al, 1
    into
crash_br:
    mov     eax, 100
    bound   eax, [crash_bounds]
crash_nm:
    mov     eax, cr0
    or      eax, 8                  ; CR0.TS
    mov     cr0, eax
    fnop
crash_int:
    int     0x80

; --- backtrace demo: crash_deep -> a -> b -> c, UD2 in c ----------------
crash_deep:
    call    crash_deep_a
    ret                             ; (never reached)
crash_deep_a:
    call    crash_deep_b
    ret
crash_deep_b:
    call    crash_deep_c
    ret
crash_deep_c:
    ud2

; --- C++ backtrace demo: kernel_crash_test() -> 3 nested calls -> #DE ---
crash_cpp:
    cmp     dword [boot_info + BI_KERNEL_READY], 0
    je      .no_kernel
    push    dword 0                 ; kind
    call    [boot_info + BI_FN_CRASH_TEST]
    add     esp, 4                  ; (not reached)
    ret
.no_kernel:
    mov     bl, C_ERR
    mov     esi, msg_no_kernel
    call    print_color
    ret

; --- #DF demo -------------------------------------------------------------
;   1. point the #GP gate (vector 13) at a selector beyond the GDT limit
;   2. raise a #GP (load a bad selector)
;   The CPU cannot deliver the #GP (the gate is broken -> a second #GP),
;   and #GP during #GP is a double fault: delivered through the task gate.
crash_df:
    mov     word [idt_start + 13 * 8 + 2], 0x28     ; gate selector 0x28: out of range
    mov     ax, 0x38
    mov     ds, ax                                  ; #GP -> delivery fails -> #DF

crash_bounds:   dd 0, 10            ; BOUND limits: 0..10

crash_table:                        ; name, handler
    dd      s_crash_div,  crash_div
    dd      s_crash_ud,   crash_ud
    dd      s_crash_gp,   crash_gp
    dd      s_crash_bp,   crash_bp
    dd      s_crash_of,   crash_of
    dd      s_crash_br,   crash_br
    dd      s_crash_nm,   crash_nm
    dd      s_crash_int,  crash_int
    dd      s_crash_deep, crash_deep
    dd      s_crash_cpp,  crash_cpp
    dd      s_crash_df,   crash_df
    dd      0

s_crash_div:    db "div", 0
s_crash_ud:     db "ud", 0
s_crash_gp:     db "gp", 0
s_crash_bp:     db "bp", 0
s_crash_of:     db "of", 0
s_crash_br:     db "br", 0
s_crash_nm:     db "nm", 0
s_crash_int:    db "int", 0
s_crash_deep:   db "deep", 0
s_crash_cpp:    db "cpp", 0
s_crash_df:     db "df", 0


; ---------------------------------------------------------------------
; cmd_slog - send the argument to the serial port through the C++ kernel
;   slog hello    ->  "[shell] hello" on COM1 (QEMU: -serial stdio)
; ---------------------------------------------------------------------
cmd_slog:
    pushad
    mov     esi, [arg_ptr]
    cmp     byte [esi], 0
    je      .usage
    cmp     dword [boot_info + BI_SERIAL_READY], 0
    je      .none
    push    esi                     ; cdecl: kernel_serial_log(const char*)
    call    [boot_info + BI_FN_SERIAL_LOG]
    add     esp, 4
    jmp     .done
.usage:
    mov     bl, C_ERR
    mov     esi, msg_slog_usage
    call    print_color
    jmp     .done
.none:
    mov     bl, C_ERR
    mov     esi, msg_slog_none
    call    print_color
.done:
    popad
    ret


; ---------------------------------------------------------------------
; cmd_ticks - PIT timer status, plus a measurement of the real tick rate
;   against the CMOS real-time clock (ticks counted during one RTC second)
; ---------------------------------------------------------------------
cmd_ticks:
    pushad
    call    print_newline

    mov     esi, k_ticks
    call    info_key
    mov     al, C_WHITE
    call    terminal_set_color
    call    pit_get_ticks           ; EDX:EAX
    call    print_dec64
    call    print_newline

    mov     esi, k_uptime
    call    info_key
    call    pit_get_uptime
    call    print_dec
    mov     esi, v_seconds
    call    info_value
    call    print_newline

    mov     esi, k_timer
    call    info_key
    mov     eax, PIT_HZ
    call    print_dec
    mov     esi, v_hz_div
    call    info_value
    mov     eax, PIT_DIVISOR
    call    print_dec
    mov     esi, v_close_paren
    call    info_value
    call    print_newline

    mov     bl, C_DIM
    mov     esi, msg_measuring
    call    print_color
    call    print_newline

    call    rtc_wait_next_second    ; align to an RTC second boundary
    jc      .no_rtc
    call    pit_get_ticks
    mov     ebp, eax
    call    rtc_wait_next_second    ; ...and count ticks until the next one
    jc      .no_rtc
    call    pit_get_ticks
    sub     eax, ebp

    mov     esi, k_measured
    call    info_key
    mov     bl, C_WHITE
    mov     [terminal_color], bl
    call    print_dec
    mov     esi, v_per_rtc
    call    info_value
    call    print_newline
    jmp     .done

.no_rtc:
    mov     bl, C_ERR
    mov     esi, msg_no_rtc
    call    print_color

.done:
    call    print_newline
    mov     al, [terminal_default]
    call    terminal_set_color
    popad
    ret


; rtc_seconds_raw - AL = CMOS seconds register (raw), after any update ends
rtc_seconds_raw:
.uip:
    mov     al, 0x0A
    call    cmos_read
    test    al, 0x80                ; update in progress?
    jnz     .uip
    xor     al, al                  ; register 0 = seconds
    call    cmos_read
    ret


; rtc_wait_next_second - idle until the RTC seconds register changes.
;   CF = 1 if it did not change within ~3 s (RTC stopped). Needs IF = 1.
rtc_wait_next_second:
    push    eax
    push    ebx
    push    ecx
    push    edx
    call    rtc_seconds_raw
    mov     bl, al
    call    pit_get_ticks
    mov     ecx, eax                ; start tick
.poll:
    call    rtc_seconds_raw
    cmp     al, bl
    jne     .changed
    call    pit_get_ticks
    sub     eax, ecx
    cmp     eax, 3 * PIT_HZ
    ja      .timeout
    hlt                             ; wake on the next tick
    jmp     .poll
.changed:
    clc
    jmp     .out
.timeout:
    stc
.out:
    pop     edx                     ; POP does not touch CF
    pop     ecx
    pop     ebx
    pop     eax
    ret


; print_dec64 - EDX:EAX = unsigned 64-bit value, printed in decimal
print_dec64:
    pushad
    mov     esi, eax                ; low
    mov     edi, edx                ; high
    xor     ecx, ecx                ; digit count
    mov     ebx, 10
.divide:
    mov     eax, edi
    xor     edx, edx
    div     ebx                     ; EAX = high / 10, EDX = high % 10
    mov     edi, eax
    mov     eax, esi
    div     ebx                     ; EDX:EAX / 10 -> EAX = low, EDX = digit
    mov     esi, eax
    push    edx
    inc     ecx
    mov     eax, edi
    or      eax, esi
    jnz     .divide
.digits:
    pop     eax
    add     al, '0'
    call    print_char
    loop    .digits
    popad
    ret


; ---------------------------------------------------------------------
; cmd_irqs - PIC mask, per-IRQ activity, spurious/unhandled counters
; ---------------------------------------------------------------------
cmd_irqs:
    pushad
    call    print_newline

    mov     bl, C_WARN
    mov     esi, irq_header
    call    print_color
    call    print_newline

    mov     al, C_WHITE
    call    terminal_set_color      ; numbers in white, labels via print_color

    call    pic_get_mask
    movzx   ebp, ax                 ; EBP = mask bits (print routines keep it)
    xor     edi, edi                ; EDI = IRQ number

.row:
    cmp     edi, 16
    jae     .summary
    cmp     dword [irq_handlers + edi * 4], 0
    jne     .show
    cmp     dword [irq_counts + edi * 4], 0
    je      .next

.show:
    mov     al, ' '
    mov     ecx, 2
    call    print_repeat
    mov     bl, C_ACCENT
    mov     esi, s_irq
    call    print_color
    mov     eax, edi
    call    print_dec
    mov     ecx, 12
    call    pad_to_column

    lea     eax, [edi + IRQ_VECTOR_BASE]
    call    print_dec
    mov     ecx, 20
    call    pad_to_column

    bt      ebp, edi
    jc      .is_masked
    mov     bl, C_GREEN
    mov     esi, s_enabled
    jmp     .state
.is_masked:
    mov     bl, C_DIM
    mov     esi, s_masked
.state:
    call    print_color
    mov     ecx, 31
    call    pad_to_column

    mov     eax, [irq_counts + edi * 4]
    call    print_dec
    call    print_newline
.next:
    inc     edi
    jmp     .row

.summary:
    call    print_newline

    mov     esi, k_picmask
    call    info_key
    movzx   eax, bp
    call    print_hex
    call    print_newline

    mov     esi, k_spurious
    call    info_key
    mov     bl, C_DIM
    mov     esi, s_irq7
    call    print_color
    mov     eax, [irq_spurious]
    call    print_dec
    mov     bl, C_DIM
    mov     esi, s_irq15
    call    print_color
    mov     eax, [irq_spurious + 4]
    call    print_dec
    call    print_newline

    mov     esi, k_unhandled
    call    info_key
    mov     eax, [irq_unhandled]
    call    print_dec
    call    print_newline

    call    print_kbmode_line
    call    print_newline

    mov     al, [terminal_default]
    call    terminal_set_color
    popad
    ret


; ---------------------------------------------------------------------
; cmd_kbmode - show or switch the keyboard input source
;   kbmode          show the current mode
;   kbmode irq      interrupt-driven (IRQ1 -> ring buffer)
;   kbmode poll     polled (driver reads port 0x60 itself)
; ---------------------------------------------------------------------
cmd_kbmode:
    pushad
    mov     esi, [arg_ptr]
    cmp     byte [esi], 0
    je      .show

    mov     edi, s_arg_irq
    call    strcmp
    je      .to_irq
    mov     edi, s_arg_poll
    call    strcmp
    je      .to_poll

    mov     bl, C_ERR
    mov     esi, msg_kbmode_usage
    call    print_color
    jmp     .done

.to_irq:
    call    keyboard_irq_enable
    jmp     .show
.to_poll:
    call    keyboard_irq_disable

.show:
    call    print_kbmode_line
.done:
    popad
    ret


; print_kbmode_line - "  Keyboard    polling" / "interrupt-driven (IRQ1)"
print_kbmode_line:
    pushad
    mov     esi, k_keyboard
    call    info_key
    cmp     byte [kb_irq_enabled], 0
    jne     .irq
    mov     esi, v_kb_poll
    call    info_value
    jmp     .done
.irq:
    mov     esi, v_kb_irq
    call    info_value
    mov     bl, C_DIM
    mov     esi, v_kb_dropped
    call    print_color
    mov     al, C_WHITE
    call    terminal_set_color
    mov     eax, [kb_dropped]
    call    print_dec
    mov     al, [terminal_default]
    call    terminal_set_color
.done:
    call    print_newline
    popad
    ret


; =====================================================================
;  Data
; =====================================================================

; Command table: name, handler, description (12 bytes per entry)
command_table:
    dd      n_help,   cmd_help,   d_help
    dd      n_clear,  cmd_clear,  d_clear
    dd      n_echo,   cmd_echo,   d_echo
    dd      n_about,  cmd_about,  d_about
    dd      n_info,   cmd_info,   d_info
    dd      n_date,   cmd_date,   d_date
    dd      n_color,  cmd_color,  d_color
    dd      n_colors, cmd_colors, d_colors
    dd      n_reboot, cmd_reboot, d_reboot
    dd      n_ticks,  cmd_ticks,  d_ticks
    dd      n_irqs,   cmd_irqs,   d_irqs
    dd      n_kbmode, cmd_kbmode, d_kbmode
    dd      n_halt,   cmd_halt,   d_halt
    dd      n_crash,  cmd_crash,  d_crash
    dd      n_slog,   cmd_slog,   d_slog
    dd      0

n_help:     db "help", 0
n_clear:    db "clear", 0
n_echo:     db "echo", 0
n_about:    db "about", 0
n_info:     db "info", 0
n_date:     db "date", 0
n_color:    db "color", 0
n_colors:   db "colors", 0
n_reboot:   db "reboot", 0
n_ticks:    db "ticks", 0
n_irqs:     db "irqs", 0
n_kbmode:   db "kbmode", 0
n_halt:     db "halt", 0
n_crash:    db "crash", 0
n_slog:     db "slog", 0

d_help:     db "List all commands", 0
d_clear:    db "Clear the screen", 0
d_echo:     db "Print text   (echo hello world)", 0
d_about:    db "Show the welcome banner", 0
d_info:     db "System information", 0
d_date:     db "Show the date and time from the RTC", 0
d_color:    db "Set the text colour   (color a)", 0
d_colors:   db "Show the colour palette", 0
d_reboot:   db "Restart the machine", 0
d_ticks:    db "Timer ticks and measured tick rate", 0
d_irqs:     db "PIC mask and per-IRQ counters", 0
d_kbmode:   db "Keyboard source   (kbmode irq|poll)", 0
d_halt:     db "Stop the CPU", 0
d_crash:    db "Trigger a CPU exception   (crash gp)", 0
d_slog:     db "Write a line to the serial port   (slog hi)", 0

; Prompt
prompt_name:    db "  littleboot ", 0
prompt_arrow:   db CH_ARROW, " ", 0

; Banner
banner_top:
    db      "  ", CH_BOX_TL
    times   BANNER_W db CH_BOX_H
    db      CH_BOX_TR, 10, 0
banner_bottom:
    db      "  ", CH_BOX_BL
    times   BANNER_W db CH_BOX_H
    db      CH_BOX_BR, 10, 0
banner_left:    db "  ", CH_BOX_V, "  ", 0
banner_right:   db CH_BOX_V, 10, 0

banner_title:       db "L I T T L E   B O O T"
banner_title_end:   db 0
banner_tagline:     db "A tiny 32-bit protected-mode playground"
banner_tagline_end: db 0
banner_hint:        db "  Type 'help' to see what you can do.", 10, 0

rainbow:        db C_ERR, C_WARN, C_GREEN, C_ACCENT, C_BLUE, C_PINK
RAINBOW_LEN     equ $ - rainbow

; Messages
help_title:         db "  Commands", 10, 0
msg_not_found:      db "  command not found: ", 0
msg_try_help:       db "  try 'help'", 10, 0
msg_color_usage:    db "  usage: color <0-F>   (see 'colors')", 10, 0
msg_colors_hint:    db "  Background number above, text colour below.", 10, 0
msg_reboot:         db "  Rebooting...", 10, 0
msg_halt:           db "  System halted. It is now safe to power off.", 10, 0
caret_c:            db "^C", 0
msg_measuring:      db "  measuring against the RTC (takes 1-2 s)...", 0
msg_no_rtc:         db "  RTC seconds did not change; cannot measure", 10, 0
msg_kbmode_usage:   db "  usage: kbmode [irq|poll]", 10, 0
msg_crash_usage:    db "  usage: crash <div|ud|gp|bp|of|br|nm|int|deep|cpp|df>", 10, 0
msg_no_kernel:      db "  the C++ kernel is not running", 10, 0
msg_slog_usage:     db "  usage: slog <text>      (writes a line to COM1)", 10, 0
msg_slog_none:      db "  serial port COM1 is not available", 10, 0
irq_header:         db "  Line      Vector  State      Count", 0
s_irq:              db "IRQ ", 0
s_enabled:          db "enabled", 0
s_masked:           db "masked", 0
s_irq7:             db "IRQ7: ", 0
s_irq15:            db "   IRQ15: ", 0
s_arg_irq:          db "irq", 0
s_arg_poll:         db "poll", 0

; 'info' text
k_os:       db "  OS", 0
k_mode:     db "  Mode", 0
k_cpu:      db "  CPU", 0
k_mem:      db "  Memory", 0
k_stage:    db "  Stage 2", 0
k_display:  db "  Display", 0
k_kernel:   db "  C++ kernel", 0
k_serial:   db "  Serial", 0
k_symbols:  db "  Symbols", 0
k_ticks:    db "  Ticks", 0
k_uptime:   db "  Uptime", 0
k_timer:    db "  Timer", 0
k_measured: db "  Measured", 0
k_picmask:  db "  PIC mask", 0
k_spurious: db "  Spurious", 0
k_unhandled: db "  Unhandled", 0
k_keyboard: db "  Keyboard", 0
v_os:       db "Little Boot 0.3", 0
v_mode:     db "32-bit protected mode, flat memory", 0
v_mb:       db " MB", 0
v_bytes:    db " bytes, loaded at 0x8000", 0
v_display:  db "VGA text 80x25, 16 colours", 0
v_kernel_up:   db "running (entry at 0x00020000)", 0
v_kernel_down: db "not running", 0
v_serial_up:   db "COM1 115200 8N1 (polled)", 0
v_serial_none: db "not available", 0
v_syms:        db " entries (for backtraces)", 0
v_seconds:  db " s", 0
v_hz_div:   db " Hz (PIT divisor ", 0
v_close_paren: db ")", 0
v_per_rtc:  db " ticks per RTC second", 0
v_kb_poll:  db "polling (driver reads port 0x60)", 0
v_kb_irq:   db "interrupt-driven (IRQ1 ring buffer)", 0
v_kb_dropped: db "  dropped: ", 0

; Shell state
input_len:      dd 0
cmd_start:      dd 0
arg_ptr:        dd 0
rtc_binary:     db 0
cpu_vendor:     times 13 db 0
input_buf:      times INPUT_MAX + 1 db 0
history_buf:    times INPUT_MAX + 1 db 0