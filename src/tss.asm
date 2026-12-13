; =====================================================================
;  tss.asm - Task State Segments and the #DF task gate
;
;  A double fault means the CPU failed to deliver an exception. The usual
;  cause of that is that the current stack or the IDT/GDT entry it needed is
;  broken, so running the #DF handler "on top of" the failed context cannot
;  be trusted. The classic fix is a TASK GATE: the CPU does a hardware task
;  switch to a fresh context (own registers, own stack), so the handler
;  starts from known-good state whatever the faulting code left behind.
;
;     IDT[8] = task gate -> GDT 0x20 (tss_df)   EIP = df_task_entry
;                                               ESP = DF_STACK_TOP
;     GDT 0x18 = tss_main   the CPU saves the interrupted state here
;                           (LTR loaded by tss_init)
;
;  df_task_entry rebuilds a normal ExceptionFrame (see exception_frame.hpp)
;  out of the registers saved in tss_main and joins the common panic path.
;  The registers shown are those of the context that was running when the
;  double fault was raised (EIP = the instruction that could not be
;  delivered). The FIRST exception is not recorded by the CPU.
;
;  This is a one-way trip: the task never returns (no IRET / task switch back).
; =====================================================================
    bits    32

TSS_SEL_MAIN        equ 0x18
TSS_SEL_DF          equ 0x20
TSS_SIZE            equ 104
IDT_GATE_TASK       equ 0x85            ; present, ring 0, task gate

; 32-bit TSS field offsets
TSS_ESP0            equ 4
TSS_SS0             equ 8
TSS_CR3             equ 28
TSS_EIP             equ 32
TSS_EFLAGS          equ 36
TSS_EAX             equ 40
TSS_ECX             equ 44
TSS_EDX             equ 48
TSS_EBX             equ 52
TSS_ESP             equ 56
TSS_EBP             equ 60
TSS_ESI             equ 64
TSS_EDI             equ 68
TSS_ES              equ 72
TSS_CS              equ 76
TSS_SS              equ 80
TSS_DS              equ 84
TSS_FS              equ 88
TSS_GS              equ 92


; ---------------------------------------------------------------------
; tss_init - patch the two TSS descriptors in the GDT with their real
;   addresses and load the task register. Call once, IF = 0.
;   All registers preserved.
; ---------------------------------------------------------------------
tss_init:
    pushad
    mov     eax, tss_main
    mov     edi, gdt_tss_main
    call    tss_patch_descriptor
    mov     eax, tss_df
    mov     edi, gdt_tss_df
    call    tss_patch_descriptor

    mov     ax, TSS_SEL_MAIN
    ltr     ax                          ; marks tss_main "busy", reads the GDT entry now
    popad
    ret

; EAX = TSS base, EDI = address of the 8-byte GDT descriptor
tss_patch_descriptor:
    mov     [edi + 2], ax               ; base 0-15
    shr     eax, 16
    mov     [edi + 4], al               ; base 16-23
    mov     [edi + 7], ah               ; base 24-31
    ret


; ---------------------------------------------------------------------
; tss_install_df_gate - make IDT vector 8 a task gate to tss_df.
;   Called by idt_init after exception_install_gates (which put the plain
;   interrupt gate exc_stub_8 there; this overwrites it).
;   All registers preserved.
; ---------------------------------------------------------------------
tss_install_df_gate:
    mov     dword [idt_start + 8 * 8],     TSS_SEL_DF << 16     ; offset 0-15 = 0, selector
    mov     dword [idt_start + 8 * 8 + 4], IDT_GATE_TASK << 8   ; reserved = 0, access, offset 16-31 = 0
    ret


; ---------------------------------------------------------------------
; df_task_entry - first instruction of the #DF task.
;   The CPU switched here on a fresh stack; because #DF has an error code
;   (always 0) it was pushed onto this stack: [esp] = error code.
; ---------------------------------------------------------------------
%macro TSS_COPY32 2                     ; frame offset, TSS offset
    mov     eax, [tss_main + %2]
    mov     [ebp + %1], eax
%endmacro

%macro TSS_COPYSEG 2                    ; frame offset, TSS offset (16-bit selector)
    movzx   eax, word [tss_main + %2]
    mov     [ebp + %1], eax
%endmacro

df_task_entry:
    cld
    mov     ebx, [esp]                  ; error code from the CPU
    sub     esp, EXF_SIZE
    mov     ebp, esp                    ; EBP = frame, like exception_common
    mov     [ebp + EXF_ERROR], ebx

    TSS_COPY32  EXF_EAX,    TSS_EAX
    TSS_COPY32  EXF_ECX,    TSS_ECX
    TSS_COPY32  EXF_EDX,    TSS_EDX
    TSS_COPY32  EXF_EBX,    TSS_EBX
    TSS_COPY32  EXF_ESP,    TSS_ESP
    TSS_COPY32  EXF_EBP,    TSS_EBP
    TSS_COPY32  EXF_ESI,    TSS_ESI
    TSS_COPY32  EXF_EDI,    TSS_EDI
    TSS_COPY32  EXF_EIP,    TSS_EIP
    TSS_COPY32  EXF_EFLAGS, TSS_EFLAGS
    TSS_COPYSEG EXF_ES,     TSS_ES
    TSS_COPYSEG EXF_CS,     TSS_CS
    TSS_COPYSEG EXF_SS,     TSS_SS
    TSS_COPYSEG EXF_DS,     TSS_DS
    TSS_COPYSEG EXF_FS,     TSS_FS
    TSS_COPYSEG EXF_GS,     TSS_GS

    mov     eax, cr0                    ; control registers are not part of the
    mov     [ebp + EXF_CR0], eax        ; saved task state: read them live
    mov     eax, cr2
    mov     [ebp + EXF_CR2], eax
    mov     eax, cr3
    mov     [ebp + EXF_CR3], eax
    mov     eax, cr4
    mov     [ebp + EXF_CR4], eax

    mov     dword [ebp + EXF_VECTOR], 8
    jmp     exception_panic             ; exceptions.asm: same path as every other fault


; ---------------------------------------------------------------------
; Task state segments (104 bytes each)
; ---------------------------------------------------------------------
align 16

; The task that normally runs. Only ever written by the CPU (on a switch away).
tss_main:
    dd      0                           ;  0 link
    dd      STACK_TOP                   ;  4 esp0 (unused: ring 0 only)
    dd      DATA_SEG                    ;  8 ss0
    times 15 dd 0                       ; 12..71
    times 6 dd 0                        ; 72..95 segment selectors
    dd      0                           ; 96 ldt
    dw      0                           ; 100 trap flag
    dw      TSS_SIZE                    ; 102 I/O map base: beyond the limit = no bitmap
%if ($ - tss_main) != TSS_SIZE
    %error "tss_main is not 104 bytes"
%endif

; The #DF task: starts in df_task_entry on its own stack.
tss_df:
    dd      0                           ;  0 link (set by the CPU)
    dd      DF_STACK_TOP                ;  4 esp0
    dd      DATA_SEG                    ;  8 ss0
    dd      0, 0, 0, 0                  ; 12..27 esp1/ss1/esp2/ss2
    dd      0                           ; 28 cr3 (paging is off)
    dd      df_task_entry               ; 32 eip
    dd      0x00000002                  ; 36 eflags: IF = 0, reserved bit 1
    dd      0, 0, 0, 0                  ; 40..55 eax ecx edx ebx
    dd      DF_STACK_TOP                ; 56 esp
    dd      0, 0, 0                     ; 60..71 ebp esi edi
    dd      DATA_SEG                    ; 72 es
    dd      CODE_SEG                    ; 76 cs
    dd      DATA_SEG                    ; 80 ss
    dd      DATA_SEG                    ; 84 ds
    dd      DATA_SEG                    ; 88 fs
    dd      DATA_SEG                    ; 92 gs
    dd      0                           ; 96 ldt
    dw      0                           ; 100 trap flag
    dw      TSS_SIZE                    ; 102 I/O map base
%if ($ - tss_df) != TSS_SIZE
    %error "tss_df is not 104 bytes"
%endif
