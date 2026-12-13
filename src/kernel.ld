/* Linker script for the C++ kernel: one flat image at 0x20000.
   objcopy -O binary turns kernel.elf into kernel.bin; .bss is not in the
   file, crt0.asm clears it at start-up. */

ENTRY(_start)

SECTIONS
{
    . = 0x20000;

    __kernel_text_start = .;
    .text : {
        KEEP(*(.text.start))        /* _start must be the very first byte */
        *(.text .text.*)
    }
    __kernel_text_end = .;

    .rodata : { *(.rodata .rodata.*) }

    .init_array : {
        __init_array_start = .;
        KEEP(*(.init_array))
        __init_array_end = .;
    }

    .data : { *(.data .data.*) }

    .bss : {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss .bss.*) *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    }

    __kernel_end = .;

    /DISCARD/ : { *(.comment) *(.eh_frame) *(.note*) *(.fini_array) *(.dtors) }
}
