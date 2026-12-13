; =====================================================================
;  exceptions.asm - CPU exception handling and the panic screen
;
;  Every CPU exception (vectors 0-31) and every unexpected software
;  interrupt (vectors 48-255) ends up here:
;
;    CPU pushes EFLAGS, CS, EIP [, error code]       (interrupt gate: IF = 0)
;    exc_stub_N:   [push 0] ; push N ; jmp exception_common
;    exception_common:
;        pushad + SS/DS/ES/FS/GS + CR0/CR2/CR3/CR4  -> exception frame
;        reload DS/ES/FS/GS with the kernel data selector
;        draw the panic screen (straight to VGA, own cursor state)
;        wait for 'R' (reboot)
;
;  Nothing here goes through print_char: the fault may have happened
;  inside the terminal code, so the panic screen never touches (or
;  trusts) the terminal state. All ex_* routines write to VGA directly
;  and keep their own cursor in ex_row / ex_col / ex_attr.
;
;  EXCEPTION FRAME (EBP points at it while the panic screen runs).
;  It is laid out as a plain C/C++ struct, lowest address first, so the
;  C++ kernel can take a pointer to it later without any conversion:
;
;      struct ExceptionFrame {
;          uint32_t cr4, cr3, cr2, cr0;
;          uint32_t gs, fs, es, ds, ss;      // low 16 bits, upper zero
;          uint32_t edi, esi, ebp, esp,      // esp = value at the fault
;                   ebx, edx, ecx, eax;
;          uint32_t vector, error_code;      // error_code = 0 if none
;          uint32_t eip, cs, eflags;         // pushed by the CPU
;      };                                    // 88 bytes
;
;  (See src/exception_frame.hpp.) Same-privilege exceptions do not push
;  ESP/SS, so the fault-time ESP is the address just above EFLAGS; the
;  stub fixes the (otherwise meaningless) PUSHAD ESP slot to hold it.
;
;  Faults point EIP AT the faulting instruction. Traps (INT3, INTO,
;  single-step, INT n) point EIP just AFTER it.
;
;  PANIC PATH
;    exception_common      captures the frame (or df_task_entry builds one
;                          from the saved TSS for a double fault, tss.asm)
;    exception_panic       common entry: EBP = frame. Switches to the private
;                          panic stack (PANIC_STACK_TOP) so a trashed kernel
;                          stack cannot stop the report, then:
;      1. exception_screen   page 1 (registers, flags, code bytes) - assembly
;      2. ex_kernel_report   full report on COM1, if the C++ kernel is up
;      3. exception_wait     R = reboot, TAB / 1 / 2 = switch page
;    Page 2 (stack dump + backtrace with symbols) is drawn by the C++ kernel
;    (panic_page.cpp). If the C++ side is not available, page 1 and the
;    reboot key still work: nothing in 1 and 3 depends on it.
;
;  #DF (vector 8) is a task gate: the CPU switches to a fresh context and
;  stack, so a double fault caused by a bad stack no longer triple-faults.
; =====================================================================
    bits    32

EX_VECTORS          equ 32
EX_VECTOR_UNKNOWN   equ 0xFFFFFFFF      ; pushed by isr_unhandled (vectors 48-255)

; Exceptions that push an error code: #DF #TS #NP #SS #GP #PF #AC #CP #VC #SX
EX_ERRCODE_MASK     equ (1<<8)|(1<<10)|(1<<11)|(1<<12)|(1<<13)|(1<<14)|(1<<17)|(1<<21)|(1<<29)|(1<<30)

; --- frame offsets from EBP -----------------------------------------
EXF_CR4             equ 0
EXF_CR3             equ 4
EXF_CR2             equ 8
EXF_CR0             equ 12
EXF_GS              equ 16
EXF_FS              equ 20
EXF_ES              equ 24
EXF_DS              equ 28
EXF_SS              equ 32
EXF_EDI             equ 36
EXF_ESI             equ 40
EXF_EBP             equ 44
EXF_ESP             equ 48
EXF_EBX             equ 52
EXF_EDX             equ 56
EXF_ECX             equ 60
EXF_EAX             equ 64
EXF_VECTOR          equ 68
EXF_ERROR           equ 72
EXF_EIP             equ 76
EXF_CS              equ 80
EXF_EFLAGS          equ 84
EXF_SIZE            equ 88

; --- panic screen layout --------------------------------------------
EX_ROW_NAME         equ 2
EX_ROW_DESC         equ 3
EX_ROW_INFO         equ 5
EX_ROW_DETAIL       equ 6                   ; and 7 for #PF
EX_ROW_STATE        equ 9                   ; divider
EX_ROW_REGS         equ 10                  ; 5 rows: 10-14
EX_ROW_FLAGS        equ 16
EX_ROW_CODE_H       equ 18                  ; divider
EX_ROW_CODE         equ 19
EX_ROW_MSG          equ 21

EX_C_HEADER         equ 0x4F                ; white on red (bg < 8: never blinks)
EX_C_FOOTER         equ 0x70                ; black on light grey

SC_R                equ 0x13                ; scancode set 1: 'R' make code
SC_TAB              equ 0x0F
SC_1                equ 0x02
SC_2                equ 0x03


; ---------------------------------------------------------------------
; Small macros
; ---------------------------------------------------------------------
%macro EX_AT 2                              ; row, column
    mov     dword [ex_row], %1
    mov     dword [ex_col], %2
%endmacro

%macro EX_ATTR 1                            ; attribute (flags untouched)
    mov     byte [ex_attr], %1
%endmacro

%macro PUSH_SEG 1                           ; push a segment register, zero-extended
    xor     eax, eax                        ; (PUSH Sreg may leave the upper 16
    mov     ax, %1                          ;  bits of the slot unwritten)
    push    eax
%endmacro


; ---------------------------------------------------------------------
; exception_install_gates - IDT vectors 0-31 -> exc_stub_N
;   Called by idt_init. All registers preserved.
; ---------------------------------------------------------------------
exception_install_gates:
    pushad
    xor     ecx, ecx
.loop:
    mov     eax, ecx
    mov     ebx, [exc_stub_table + ecx * 4]
    mov     dl, IDT_GATE_INT32
    call    idt_set_gate
    inc     ecx
    cmp     ecx, EX_VECTORS
    jb      .loop
    popad
    ret


; ---------------------------------------------------------------------
; The 32 stubs. Vectors that get no error code from the CPU push a
; dummy 0 so every frame looks the same.
; ---------------------------------------------------------------------
%assign n 0
%rep EX_VECTORS
exc_stub_ %+ n:
%if ((EX_ERRCODE_MASK >> n) & 1) == 0
    push    dword 0                         ; no CPU error code: dummy
%endif
    push    dword n
    jmp     exception_common
%assign n n+1
%endrep

exc_stub_table:
%assign n 0
%rep EX_VECTORS
    dd      exc_stub_ %+ n
%assign n n+1
%endrep


; ---------------------------------------------------------------------
; exception_common - capture state, show the panic screen, never returns
; ---------------------------------------------------------------------
exception_common:
    pushad
    PUSH_SEG ss
    PUSH_SEG ds
    PUSH_SEG es
    PUSH_SEG fs
    PUSH_SEG gs
    mov     eax, cr0
    push    eax
    mov     eax, cr2
    push    eax
    mov     eax, cr3
    push    eax
    mov     eax, cr4                        ; needs a Pentium-class CPU
    push    eax

    cld
    mov     ax, DATA_SEG                    ; the faulting code may have left
    mov     ds, ax                          ; any selector in these
    mov     es, ax
    mov     fs, ax
    mov     gs, ax

    mov     ebp, esp                        ; EBP = frame, for the whole panic
    lea     eax, [ebp + EXF_SIZE]           ; ESP at the moment of the fault
    mov     [ebp + EXF_ESP], eax

    ; fall through

; ---------------------------------------------------------------------
; exception_panic - common panic entry. EBP = a complete ExceptionFrame
;   (from exception_common above, or built by df_task_entry in tss.asm).
; ---------------------------------------------------------------------
exception_panic:
    cmp     dword [ex_active], 0            ; did the panic code itself fault?
    jne     ex_nested                       ; (stay on this stack: it holds the frame)
    mov     dword [ex_active], 1

    mov     esp, PANIC_STACK_TOP            ; private stack: independent of whatever
                                            ; state the faulting code left ESP in
    call    exception_screen                ; page 1, assembly only
    call    ex_kernel_report                ; COM1 report, C++ (skipped if not ready)
    jmp     exception_wait


; ---------------------------------------------------------------------
; ex_kernel_report - hand the frame to the C++ kernel for the serial log.
;   Does nothing until kmain() has published its hooks. cdecl; EBP is
;   callee-saved so the frame pointer survives the call.
; ---------------------------------------------------------------------
ex_kernel_report:
    cmp     dword [boot_info + BI_KERNEL_READY], 0
    je      .skip
    push    ebp                             ; arg: const ExceptionFrame*
    call    [boot_info + BI_FN_CRASH_REPORT]
    add     esp, 4
.skip:
    ret


; ---------------------------------------------------------------------
; ex_draw_page2 - panic page 2 (stack dump + backtrace), drawn by C++
; ---------------------------------------------------------------------
ex_draw_page2:
    cmp     dword [boot_info + BI_KERNEL_READY], 0
    je      .unavailable
    push    ebp
    call    [boot_info + BI_FN_PANIC_PAGE]
    add     esp, 4
    ret
.unavailable:
    call    ex_chrome
    EX_AT   EX_ROW_NAME, 2
    EX_ATTR C_WARN
    mov     esi, s_no_kernel
    call    ex_puts
    EX_AT   EX_ROW_DESC, 2
    EX_ATTR C_DEFAULT
    mov     esi, s_no_kernel2
    call    ex_puts
    ret


; ---------------------------------------------------------------------
; exception_wait - freeze with the screen showing
;   R = reboot, TAB = other page, 1 / 2 = page 1 / page 2.
;   IF is 0, so the keyboard is polled directly (port 0x60), whatever
;   mode the shell had selected.
; ---------------------------------------------------------------------
exception_wait:
    mov     dword [ex_page], 1
    mov     ecx, 16                         ; drop anything typed before the crash
.drain:
    in      al, 0x64
    test    al, 1
    jz      .wait
    in      al, 0x60
    loop    .drain

.wait:
    pause
    in      al, 0x64
    test    al, 1
    jz      .wait
    mov     ah, al
    in      al, 0x60
    test    ah, 0x20                        ; mouse byte: ignore
    jnz     .wait
    cmp     al, SC_R                        ; make codes only (releases have bit 7)
    je      ex_reboot
    cmp     al, SC_TAB
    je      .toggle
    cmp     al, SC_1
    je      .page1
    cmp     al, SC_2
    je      .page2
    jmp     .wait

.toggle:
    mov     eax, 3
    sub     eax, [ex_page]                  ; 1 <-> 2
    jmp     .show
.page1:
    mov     eax, 1
    jmp     .show
.page2:
    mov     eax, 2
.show:
    cmp     eax, [ex_page]
    je      .wait
    mov     [ex_page], eax
    cmp     eax, 1
    jne     .draw2
    call    exception_screen
    jmp     .wait
.draw2:
    call    ex_draw_page2
    jmp     .wait


; ex_reboot - pulse the CPU reset line; if that does nothing, force a triple fault
ex_reboot:
    mov     ecx, 0x10000                    ; bounded wait for the controller
.kbc:
    in      al, 0x64
    test    al, 2
    jz      .reset
    loop    .kbc
.reset:
    mov     al, 0xFE                        ; pulse the CPU reset line
    out     0x64, al

    lidt    [ex_null_idt]                   ; fallback if that did nothing:
    int3                                    ; no IDT -> #GP -> #DF -> triple fault

ex_halt:
    cli
.h: hlt
    jmp     .h


; ---------------------------------------------------------------------
; ex_nested - the panic code itself took an exception. Trust nothing:
;   write one line straight into row 23, then wait for R (reboot only).
; ---------------------------------------------------------------------
ex_nested:
    mov     edi, VGA_MEMORY + (VGA_HEIGHT - 2) * ROW_BYTES
    mov     esi, s_nested
    mov     ah, EX_C_HEADER
.t:
    lodsb
    test    al, al
    jz      .vec
    mov     [edi], ax
    add     edi, 2
    jmp     .t
.vec:
    mov     ebx, [ebp + EXF_VECTOR]
    call    ex_raw_hex
    mov     esi, s_nested_eip
    mov     ah, EX_C_HEADER
.t2:
    lodsb
    test    al, al
    jz      .eip
    mov     [edi], ax
    add     edi, 2
    jmp     .t2
.eip:
    mov     ebx, [ebp + EXF_EIP]
    call    ex_raw_hex

.keys:                                      ; R still reboots
    pause
    in      al, 0x64
    test    al, 1
    jz      .keys
    mov     ah, al
    in      al, 0x60
    test    ah, 0x20
    jnz     .keys
    cmp     al, SC_R
    jne     .keys
    jmp     ex_reboot

; ex_raw_hex - EBX = value, EDI = VGA cell; writes 8 digits (white on red)
ex_raw_hex:
    mov     ecx, 8
.d:
    rol     ebx, 4
    mov     al, bl
    and     al, 0x0F
    add     al, '0'
    cmp     al, '9'
    jbe     .w
    add     al, 'A' - '9' - 1
.w:
    mov     ah, EX_C_HEADER
    mov     [edi], ax
    add     edi, 2
    loop    .d
    ret


; =====================================================================
;  The panic screen
; =====================================================================

; ex_chrome - wipe the screen and draw the red header and grey footer bars
ex_chrome:
    pushad
    cld
    mov     edi, VGA_MEMORY
    mov     ecx, VGA_WIDTH * VGA_HEIGHT
    mov     ax, 0x0720
    rep     stosw

    mov     esi, ex_header                  ; draw_bar is stateless (terminal.asm)
    mov     edi, VGA_MEMORY
    mov     ah, EX_C_HEADER
    call    draw_bar
    mov     esi, ex_footer
    mov     edi, VGA_MEMORY + (VGA_HEIGHT - 1) * ROW_BYTES
    mov     ah, EX_C_FOOTER
    call    draw_bar
    popad
    ret


; exception_screen - EBP = frame. Draws page 1, returns.
exception_screen:
    pushad

    mov     dx, 0x3D4                       ; hide the hardware cursor
    mov     al, 0x0A
    out     dx, al
    inc     dx
    mov     al, 0x20
    out     dx, al

    call    ex_chrome                       ; wipe + header + footer

    ; EBX = index into the name tables (32 = "unexpected interrupt")
    mov     ebx, [ebp + EXF_VECTOR]
    cmp     ebx, EX_VECTORS
    jb      .known
    mov     ebx, EX_VECTORS
.known:

    EX_AT   EX_ROW_NAME, 2
    EX_ATTR C_ERR
    mov     esi, [ex_name_table + ebx * 4]
    call    ex_puts
    EX_AT   EX_ROW_DESC, 2
    EX_ATTR C_DEFAULT
    mov     esi, [ex_desc_table + ebx * 4]
    call    ex_puts

    ; ---- vector / error code / uptime ----
    EX_AT   EX_ROW_INFO, 2
    mov     esi, s_vector
    call    ex_label
    mov     eax, [ebp + EXF_VECTOR]
    cmp     eax, EX_VECTORS
    jae     .vec_unknown
    call    ex_dec
    mov     esi, s_paren_0x
    call    ex_puts
    mov     edx, 2
    call    ex_hex
    mov     al, ')'
    call    ex_putc
    jmp     .vec_done
.vec_unknown:
    mov     esi, s_vec_unknown
    call    ex_puts
.vec_done:

    mov     dword [ex_col], 26
    mov     esi, s_errcode
    call    ex_label
    mov     eax, [ebp + EXF_VECTOR]
    cmp     eax, EX_VECTORS
    jae     .no_err
    mov     ecx, EX_ERRCODE_MASK
    bt      ecx, eax
    jnc     .no_err
    mov     esi, s_0x
    call    ex_puts
    mov     eax, [ebp + EXF_ERROR]
    mov     edx, 8
    call    ex_hex
    jmp     .err_done
.no_err:
    EX_ATTR C_DIM
    mov     esi, s_none
    call    ex_puts
.err_done:

    mov     dword [ex_col], 54
    mov     esi, s_uptime
    call    ex_label
    mov     eax, [pit_uptime]
    call    ex_dec
    mov     esi, s_seconds
    call    ex_puts

    call    ex_detail

    ; ---- CPU state ----
    EX_AT   EX_ROW_STATE, 0
    mov     esi, s_div_state
    call    ex_divider
    call    ex_regs
    call    ex_flags

    ; ---- code at EIP ----
    EX_AT   EX_ROW_CODE_H, 0
    mov     esi, s_div_code
    call    ex_divider
    call    ex_code

    ; one-line call trace on EX_ROW_MSG (C++; skipped if the kernel is not up)
    cmp     dword [boot_info + BI_KERNEL_READY], 0
    je      .no_strip
    push    ebp
    call    [boot_info + BI_FN_TRACE_STRIP]
    add     esp, 4
    jmp     .strip_done
.no_strip:
    EX_AT   EX_ROW_MSG, 2
    EX_ATTR C_WARN
    mov     esi, s_fatal
    call    ex_puts
.strip_done:
    EX_AT   EX_ROW_MSG + 1, 2
    EX_ATTR C_DIM
    mov     esi, s_frozen
    call    ex_puts

    popad
    ret


; ---------------------------------------------------------------------
; ex_detail - decode the error code for selector-type faults and #PF
; ---------------------------------------------------------------------
ex_detail:
    pushad
    mov     eax, [ebp + EXF_VECTOR]
    cmp     eax, 14
    je      .pf
    sub     eax, 10                         ; #TS #NP #SS #GP = 10..13
    cmp     eax, 3
    jbe     .sel
    jmp     .done

.sel:
    EX_AT   EX_ROW_DETAIL, 2
    mov     ebx, [ebp + EXF_ERROR]
    test    ebx, ebx
    jnz     .sel_nz
    EX_ATTR C_DEFAULT
    mov     esi, s_sel_zero
    call    ex_puts
    jmp     .done
.sel_nz:
    EX_ATTR C_ACCENT
    mov     esi, s_sel_lbl
    call    ex_puts
    EX_ATTR C_WHITE
    mov     esi, s_gdt
    test    bl, 2                           ; bit 1: selector indexes the IDT
    jz      .not_idt
    mov     esi, s_idt
    jmp     .tbl
.not_idt:
    test    bl, 4                           ; bit 2: LDT
    jz      .tbl
    mov     esi, s_ldt
.tbl:
    call    ex_puts
    EX_ATTR C_DEFAULT
    mov     esi, s_index
    call    ex_puts
    EX_ATTR C_WHITE
    mov     eax, ebx
    shr     eax, 3
    and     eax, 0x1FFF
    call    ex_dec
    EX_ATTR C_DEFAULT
    mov     esi, s_selector
    call    ex_puts
    EX_ATTR C_WHITE
    mov     eax, ebx
    and     eax, 0xFFFC
    mov     edx, 4
    call    ex_hex
    mov     al, ')'
    call    ex_putc
    test    bl, 1                           ; bit 0: external event
    jz      .done
    EX_ATTR C_WARN
    mov     esi, s_ext
    call    ex_puts
    jmp     .done

.pf:
    EX_AT   EX_ROW_DETAIL, 2
    mov     ebx, [ebp + EXF_ERROR]
    EX_ATTR C_ACCENT
    mov     esi, s_pf_lbl
    call    ex_puts
    EX_ATTR C_WHITE
    mov     esi, s_pf_np
    test    bl, 1                           ; P: 0 = not present, 1 = protection
    jz      .pf1
    mov     esi, s_pf_prot
.pf1:
    call    ex_puts
    mov     esi, s_pf_rd
    test    bl, 2                           ; W/R
    jz      .pf2
    mov     esi, s_pf_wr
.pf2:
    call    ex_puts
    mov     esi, s_pf_sup
    test    bl, 4                           ; U/S
    jz      .pf3
    mov     esi, s_pf_usr
.pf3:
    call    ex_puts
    test    bl, 8                           ; RSVD
    jz      .pf4
    mov     esi, s_pf_rsvd
    call    ex_puts
.pf4:
    test    bl, 16                          ; I/D
    jz      .pf5
    mov     esi, s_pf_fetch
    call    ex_puts
.pf5:
    EX_AT   EX_ROW_DETAIL + 1, 2
    EX_ATTR C_ACCENT
    mov     esi, s_pf_addr
    call    ex_puts
    EX_ATTR C_WHITE
    mov     esi, s_0x
    call    ex_puts
    mov     eax, [ebp + EXF_CR2]
    mov     edx, 8
    call    ex_hex

.done:
    popad
    ret


; ---------------------------------------------------------------------
; ex_regs - 20 registers in a 4-column grid, driven by ex_reg_table
; ---------------------------------------------------------------------
%macro EX_REG 3                             ; "LBL=", frame offset, hex digits
    db      %1, %2, %3
%endmacro

ex_regs:
    pushad
    mov     esi, ex_reg_table
    xor     edi, edi
.next:
    cmp     edi, EX_REG_COUNT
    jae     .done
    mov     eax, edi
    shr     eax, 2
    add     eax, EX_ROW_REGS
    mov     [ex_row], eax
    mov     eax, edi
    and     eax, 3
    imul    eax, 20
    add     eax, 2
    mov     [ex_col], eax

    EX_ATTR C_ACCENT
    mov     ecx, 4
.label:
    lodsb
    call    ex_putc
    loop    .label

    EX_ATTR C_WHITE
    movzx   eax, byte [esi]                 ; offset into the frame
    mov     eax, [ebp + eax]
    movzx   edx, byte [esi + 1]             ; digits to show
    call    ex_hex
    add     esi, 2
    inc     edi
    jmp     .next
.done:
    popad
    ret

ex_reg_table:
    EX_REG  "EAX=", EXF_EAX,    8
    EX_REG  "EBX=", EXF_EBX,    8
    EX_REG  "ECX=", EXF_ECX,    8
    EX_REG  "EDX=", EXF_EDX,    8
    EX_REG  "ESI=", EXF_ESI,    8
    EX_REG  "EDI=", EXF_EDI,    8
    EX_REG  "EBP=", EXF_EBP,    8
    EX_REG  "ESP=", EXF_ESP,    8
    EX_REG  "EIP=", EXF_EIP,    8
    EX_REG  "EFL=", EXF_EFLAGS, 8
    EX_REG  " CS=", EXF_CS,     4
    EX_REG  " SS=", EXF_SS,     4
    EX_REG  " DS=", EXF_DS,     4
    EX_REG  " ES=", EXF_ES,     4
    EX_REG  " FS=", EXF_FS,     4
    EX_REG  " GS=", EXF_GS,     4
    EX_REG  "CR0=", EXF_CR0,    8
    EX_REG  "CR2=", EXF_CR2,    8
    EX_REG  "CR3=", EXF_CR3,    8
    EX_REG  "CR4=", EXF_CR4,    8
EX_REG_COUNT    equ 20


; ---------------------------------------------------------------------
; ex_flags - EFLAGS bits by name: set = yellow, clear = dim
; ---------------------------------------------------------------------
%macro EX_FLAG 2                            ; bit number, 2-letter name
    db      %1, %2
%endmacro

ex_flags:
    pushad
    EX_AT   EX_ROW_FLAGS, 2
    EX_ATTR C_ACCENT
    mov     esi, s_eflags
    call    ex_puts

    mov     ebx, [ebp + EXF_EFLAGS]
    mov     esi, ex_flag_table
    mov     ecx, EX_FLAG_COUNT
.next:
    movzx   eax, byte [esi]
    bt      ebx, eax
    jc      .set
    EX_ATTR C_DIM
    jmp     .print
.set:
    EX_ATTR C_WARN
.print:
    mov     al, [esi + 1]
    call    ex_putc
    mov     al, [esi + 2]
    call    ex_putc
    mov     al, ' '
    call    ex_putc
    add     esi, 3
    loop    .next

    EX_ATTR C_ACCENT
    mov     esi, s_iopl
    call    ex_puts
    mov     eax, ebx
    shr     eax, 12
    and     eax, 3
    EX_ATTR C_WHITE
    call    ex_dec
    popad
    ret

ex_flag_table:
    EX_FLAG  0, "CF"
    EX_FLAG  2, "PF"
    EX_FLAG  4, "AF"
    EX_FLAG  6, "ZF"
    EX_FLAG  7, "SF"
    EX_FLAG  8, "TF"
    EX_FLAG  9, "IF"
    EX_FLAG 10, "DF"
    EX_FLAG 11, "OF"
    EX_FLAG 14, "NT"
    EX_FLAG 16, "RF"
    EX_FLAG 17, "VM"
    EX_FLAG 18, "AC"
    EX_FLAG 21, "ID"
EX_FLAG_COUNT   equ 14


; ---------------------------------------------------------------------
; ex_code - 16 bytes at EIP (the first one is the faulting instruction,
;   for faults; for traps it is the instruction after the trapping one)
; ---------------------------------------------------------------------
ex_code:
    pushad
    EX_AT   EX_ROW_CODE, 2
    EX_ATTR C_ACCENT
    mov     esi, s_eip_sp
    call    ex_puts
    mov     ebx, [ebp + EXF_EIP]
    EX_ATTR C_WHITE
    mov     eax, ebx
    mov     edx, 8
    call    ex_hex
    EX_ATTR C_DIM
    mov     al, ':'
    call    ex_putc
    mov     al, ' '
    call    ex_putc

    cmp     ebx, 0xFFFFFFF0                 ; never read across the 4 GB limit
    ja      .done
    EX_ATTR C_WHITE                         ; first byte stands out
    xor     ecx, ecx
.byte:
    movzx   eax, byte [ebx + ecx]
    mov     edx, 2
    call    ex_hex
    mov     al, ' '
    call    ex_putc
    EX_ATTR C_DEFAULT
    inc     ecx
    cmp     ecx, 16
    jb      .byte
.done:
    popad
    ret


; =====================================================================
;  Direct-to-VGA text primitives (own cursor, no terminal state)
;  All preserve every register.
; =====================================================================

; ex_putc - AL = character; 10 = newline (column 0, next row). Clips.
ex_putc:
    pushad
    cmp     al, 10
    je      .nl
    mov     ecx, [ex_col]
    cmp     ecx, VGA_WIDTH
    jae     .out
    mov     edx, [ex_row]
    cmp     edx, VGA_HEIGHT
    jae     .out
    imul    edx, VGA_WIDTH
    add     edx, ecx
    mov     ah, [ex_attr]
    mov     [VGA_MEMORY + edx * 2], ax
    inc     dword [ex_col]
    jmp     .out
.nl:
    mov     dword [ex_col], 0
    inc     dword [ex_row]
.out:
    popad
    ret

; ex_puts - ESI = NUL-terminated string
ex_puts:
    push    esi
    push    eax
.l:
    lodsb
    test    al, al
    jz      .d
    call    ex_putc
    jmp     .l
.d:
    pop     eax
    pop     esi
    ret

; ex_label - ESI = label text; label colour, then switch to value colour
ex_label:
    EX_ATTR C_ACCENT
    call    ex_puts
    EX_ATTR C_WHITE
    ret

; ex_hex - EAX = value, EDX = number of low hex digits to print (1-8)
ex_hex:
    pushad
    mov     ebx, eax
    mov     ecx, 8
    sub     ecx, edx
    shl     ecx, 2
    shl     ebx, cl                         ; drop the digits we do not show
    mov     ecx, edx
.d:
    rol     ebx, 4
    mov     al, bl
    and     al, 0x0F
    cmp     al, 9
    jbe     .digit
    add     al, 'A' - 10
    jmp     .out
.digit:
    add     al, '0'
.out:
    call    ex_putc
    loop    .d
    popad
    ret

; ex_dec - EAX = unsigned value in decimal
ex_dec:
    pushad
    mov     ebx, 10
    xor     ecx, ecx
.c:
    xor     edx, edx
    div     ebx
    push    edx
    inc     ecx
    test    eax, eax
    jnz     .c
.p:
    pop     eax
    add     al, '0'
    call    ex_putc
    loop    .p
    popad
    ret

; ex_divider - ESI = title. Rule across the row, title in the left part.
;   The row comes from ex_row.
ex_divider:
    pushad
    mov     dword [ex_col], 1
    EX_ATTR C_DIM
    mov     al, CH_HLINE
    call    ex_putc
    call    ex_putc
    mov     al, ' '
    call    ex_putc
    EX_ATTR C_ACCENT
    call    ex_puts
    EX_ATTR C_DIM
    mov     al, ' '
    call    ex_putc
.fill:
    cmp     dword [ex_col], VGA_WIDTH - 1
    jae     .done
    mov     al, CH_HLINE
    call    ex_putc
    jmp     .fill
.done:
    popad
    ret


; =====================================================================
;  Static data
; =====================================================================

; Header / footer bars: exactly 80 characters each
ex_header:
    db      ' ', CH_SHADE1, CH_SHADE2, CH_SHADE3, ' KERNEL PANIC '
    db      CH_SHADE3, CH_SHADE2, CH_SHADE1, ' ', CH_VLINE
    db      ' LITTLE BOOT: unhandled CPU exception'
    times   80 - ($ - ex_header) db ' '

ex_footer:
    db      ' R ', CH_VLINE, ' reboot ', CH_VLINE
    db      ' TAB/2 stack dump + backtrace ', CH_VLINE
    db      ' interrupts off '
    times   80 - 10 - ($ - ex_footer) db ' '
    db      ' page 1/2 '

s_vector:       db "VECTOR ", 0
s_errcode:      db "ERROR CODE ", 0
s_uptime:       db "UPTIME ", 0
s_seconds:      db " s", 0
s_paren_0x:     db " (0x", 0
s_0x:           db "0x", 0
s_none:         db "none", 0
s_vec_unknown:  db "?? (48-255)", 0
s_div_state:    db "CPU STATE", 0
s_div_code:     db "CODE AT EIP", 0
s_eflags:       db "EFLAGS  ", 0
s_iopl:         db "IOPL=", 0
s_eip_sp:       db "EIP ", 0
s_fatal:        db "This exception is fatal: the kernel cannot continue.", 0
s_frozen:       db "Interrupts are off. R = restart     TAB = stack dump + backtrace (page 2)", 0

s_sel_zero:     db "Error code 0: no selector involved (privileged op, bad operand, null selector).", 0
s_sel_lbl:      db "SELECTOR  ", 0
s_gdt:          db "GDT", 0
s_idt:          db "IDT", 0
s_ldt:          db "LDT", 0
s_index:        db " index ", 0
s_selector:     db "  (selector 0x", 0
s_ext:          db "  EXT: caused by an external event", 0

s_pf_lbl:       db "PAGE FAULT  ", 0
s_pf_np:        db "page not present", 0
s_pf_prot:      db "protection violation", 0
s_pf_rd:        db " on read", 0
s_pf_wr:        db " on write", 0
s_pf_sup:       db " in supervisor mode", 0
s_pf_usr:       db " in user mode", 0
s_pf_rsvd:      db ", reserved bit set", 0
s_pf_fetch:     db ", instruction fetch", 0
s_pf_addr:      db "FAULT ADDRESS (CR2)  ", 0

s_nested:       db " NESTED EXCEPTION INSIDE THE PANIC HANDLER  vector=", 0
s_nested_eip:   db "  eip=", 0
s_no_kernel:    db "Page 2 is unavailable: the C++ kernel is not running.", 0
s_no_kernel2:   db "(it publishes the stack/backtrace hooks in kmain(); press 1 for page 1, R to restart)", 0

; Exception names and one-line descriptions, vectors 0-31, then entry 32
; for "unexpected interrupt" (isr_unhandled).
%assign EX_IDX 0
%macro EXC_INFO 2
ex_name_ %+ EX_IDX: db %1, 0
ex_desc_ %+ EX_IDX: db %2, 0
%assign EX_IDX EX_IDX+1
%endmacro

    EXC_INFO "#DE  Divide Error",              "Division by zero, or the quotient does not fit (DIV / IDIV)."
    EXC_INFO "#DB  Debug",                     "Single-step or hardware breakpoint. A trap: EIP is AFTER the instruction."
    EXC_INFO "NMI  Non-Maskable Interrupt",    "Hardware error signalled on the NMI pin (memory parity, chipset)."
    EXC_INFO "#BP  Breakpoint",                "INT3 executed. A trap: EIP is AFTER the instruction."
    EXC_INFO "#OF  Overflow",                  "INTO executed with OF set. A trap: EIP is AFTER the instruction."
    EXC_INFO "#BR  BOUND Range Exceeded",      "BOUND: the array index is outside the limits stored in memory."
    EXC_INFO "#UD  Invalid Opcode",            "UD2, or bytes that are not a valid instruction (see the code bytes)."
    EXC_INFO "#NM  Device Not Available",      "x87/SSE instruction while CR0.TS is set, or no FPU is present."
    EXC_INFO "#DF  Double Fault",              "A second exception occurred while the CPU was delivering the first."
    EXC_INFO "---  Coprocessor Segment Overrun", "Legacy 386-era x87 fault. Modern CPUs never raise it."
    EXC_INFO "#TS  Invalid TSS",               "The Task State Segment is invalid or inconsistent."
    EXC_INFO "#NP  Segment Not Present",       "A segment or gate descriptor with the Present bit clear was used."
    EXC_INFO "#SS  Stack-Segment Fault",       "Stack limit exceeded, or the stack segment is not present."
    EXC_INFO "#GP  General Protection Fault",  "Bad selector, limit or privilege violation, or a privileged instruction."
    EXC_INFO "#PF  Page Fault",                "Paging: the page is not present, or the access rights were violated."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "#MF  x87 Floating-Point Error",  "Unmasked x87 floating-point exception."
    EXC_INFO "#AC  Alignment Check",           "Unaligned memory access with CR0.AM and EFLAGS.AC set."
    EXC_INFO "#MC  Machine Check",             "The CPU detected an internal or bus hardware error."
    EXC_INFO "#XM  SIMD Floating-Point Exception", "Unmasked SSE floating-point exception."
    EXC_INFO "#VE  Virtualization Exception",  "EPT violation delivered as an exception (virtualisation)."
    EXC_INFO "#CP  Control Protection",        "Control-flow enforcement (CET) violation."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "#HV  Hypervisor Injection",      "Hypervisor injection exception (AMD SEV-SNP)."
    EXC_INFO "#VC  VMM Communication",         "VMM communication exception (AMD SEV-ES)."
    EXC_INFO "#SX  Security Exception",        "Security exception (AMD SVM)."
    EXC_INFO "---  Reserved",                  "Reserved by Intel. The CPU never raises this vector."
    EXC_INFO "INT  Unexpected Interrupt",      "A vector in 48-255 has no handler (stray hardware or a software INT n)."

ex_name_table:
%assign n 0
%rep EX_VECTORS + 1
    dd      ex_name_ %+ n
%assign n n+1
%endrep

ex_desc_table:
%assign n 0
%rep EX_VECTORS + 1
    dd      ex_desc_ %+ n
%assign n n+1
%endrep

; Panic-screen state (private: nothing outside this file touches it)
align 4
ex_active:      dd 0                    ; 1 once the panic screen has started
ex_page:        dd 1                    ; page currently on screen (1 or 2)
ex_row:         dd 0
ex_col:         dd 0
ex_attr:        db C_DEFAULT
ex_null_idt:    dw 0                    ; empty IDT, used to force a triple fault
                dd 0