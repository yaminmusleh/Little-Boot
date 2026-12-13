# `little-boot`

<p align="center">

**A tiny x86 bootloader evolving into a minimal operating system.**

Exploring BIOS boot, disk I/O, protected mode, hardware interrupts, CPU exceptions, crash diagnostics, and the fundamentals of operating system development.

</p>

<p align="center">
  <img src="docs/screenshot2.png" alt="little-boot terminal running in QEMU" width="720">
</p>

---

## About

`little-boot` is a small x86 project written from scratch in NASM assembly and freestanding C++. It explores what happens when a computer boots, how the BIOS interacts with the CPU, and how software can run before an operating system exists.

What started as a 512-byte boot sector has evolved into a two-stage bootloader that enters a **32-bit protected-mode environment**, hands control to a small **C++ kernel**, and launches an interactive terminal.

Stage 1 is loaded by the BIOS and reads everything else from disk in one go: Stage 2 (assembly), the C++ kernel and a generated symbol table. Stage 2 enables the A20 line, loads a Global Descriptor Table, and switches the CPU into protected mode. The assembly kernel entry point then sets up the task state segments, the Interrupt Descriptor Table (CPU exceptions, a task-gate double fault and hardware IRQs), remaps the Programmable Interrupt Controller, configures the Programmable Interval Timer, and calls `kmain()` in C++.

The result is a small environment with its own VGA text terminal, PS/2 keyboard driver, hardware interrupt handling, timer, serial logging, and an interactive shell. When the CPU faults, a two-page crash screen shows the registers, the stack and a symbolised backtrace, and a full report goes to the serial port. No BIOS services are used once protected mode is entered.

The project is developed and tested using QEMU, with the long-term goal of evolving it into a minimal operating system.

## Current Features

**Boot process (16-bit real mode)**

- [x] BIOS boot-sector entry and boot signature (`0xAA55`)
- [x] Stack and segment initialization
- [x] Stage 1 bootloader (exactly 512 bytes, verified at build time)
- [x] BIOS disk loading via `INT 0x13` with retries
- [x] Multi-sector loading, advancing the destination segment so the payload can be larger than 64 KB (payload size is calculated by the Makefile)
- [x] Stage 2 loaded and executed at `0x8000`, C++ kernel at `0x20000`, symbol table at `0x40000`
- [x] A20 line enabled
- [x] Global Descriptor Table (flat 4 GB code and data segments, plus two TSS descriptors)
- [x] Switch to 32-bit protected mode

**Kernel entry point**

- [x] Assembly entry (`entry.asm`): TSS, IDT, PIC, PIT and terminal brought up in a fixed order
- [x] `BootInfo` struct shared between assembly and C++ (`src/boot_info.hpp`), including the hooks the C++ kernel publishes back to the assembly side
- [x] C++ start-up (`crt0.asm`): clears `.bss`, runs global constructors, calls `kmain()`
- [x] `kmain()` initialises serial and the symbol table, publishes its hooks, enables interrupts and starts the shell
- [x] Freestanding C++20 build (no libc, exceptions, RTTI or SSE) linked with its own linker script
- [x] The assembly crash path never depends on the C++ kernel: if it is not running, the register panic screen and reboot key still work

**Terminal and shell (32-bit protected mode)**

- [x] Direct VGA text-mode output at `0xB8000` (80x25)
- [x] Custom 16-colour palette, with blink disabled so all 16 colours work as backgrounds
- [x] Fixed title bar and status bar with a scrolling terminal area between them
- [x] Hardware cursor tracking
- [x] PS/2 keyboard driver (scancode set 1, Shift, Caps Lock, Ctrl, arrow keys)
- [x] Polling and interrupt-driven keyboard input modes
- [x] IRQ-driven keyboard input using a ring buffer
- [x] Line editor with a 64-character input buffer, Backspace and one-command history
- [x] Case-insensitive command dispatch
- [x] Hexadecimal and decimal number printing
- [x] Real-time clock (CMOS RTC) and RAM size readout
- [x] CPU vendor readout via `CPUID`

**Interrupts and timer**

- [x] Runtime-initialized Interrupt Descriptor Table (IDT)
- [x] IDT gates for hardware interrupt vectors 32–47
- [x] Programmable Interrupt Controller (8259 PIC) remapping
- [x] IRQ stubs and shared interrupt dispatcher for IRQ0–IRQ15
- [x] Interrupt handler registration and unregistration
- [x] IRQ masking and unmasking
- [x] End-of-Interrupt (EOI) signaling
- [x] Spurious IRQ7 and IRQ15 detection
- [x] Per-IRQ interrupt counters
- [x] Programmable Interval Timer (PIT) configured at approximately 100 Hz
- [x] 64-bit timer tick counter and uptime tracking
- [x] Timer display integrated into the terminal title bar
- [x] QEMU-based testing of hardware interrupt functionality

**CPU exceptions and diagnostics**

- [x] IDT gates and stubs for all 32 CPU exception vectors (0–31)
- [x] Unexpected interrupts (vectors 48–255) routed to the same handler
- [x] Uniform exception frame (dummy error code for vectors that push none), laid out as a C++ struct (`src/exception_frame.hpp`) that the C++ kernel reads directly
- [x] Register capture: general registers, segment registers, `EIP`, `EFLAGS`, `CR0`/`CR2`/`CR3`/`CR4`, and the fault-time `ESP`
- [x] Full-screen panic screen drawn straight to VGA, independent of the terminal state
- [x] Exception name and description for every vector
- [x] Error-code decoding: selector index and table for `#GP`/`#SS`/`#NP`/`#TS`, and cause bits plus the `CR2` fault address for `#PF`
- [x] `EFLAGS` shown bit by bit, plus 16 code bytes at `EIP`
- [x] Panic runs on its own private stack
- [x] **Two-page panic screen:** page 1 has registers, flags, code bytes and a one-line call trace; page 2 has a stack dump and a symbolised backtrace (`TAB`, `1` and `2` switch pages)
- [x] **Backtrace:** the stack is scanned and a word is kept only if it points into code and a `CALL` instruction precedes it. Frames confirmed through the EBP chain (C++) are marked `fp`, interrupted contexts `irq`
- [x] **Symbol table** generated at build time from the NASM map file and `nm`, so addresses show as `function+0xOFFSET`
- [x] **Serial logging:** COM1 at 115200 8N1 (polled, safe with interrupts off), with a kernel boot log and a complete crash report (registers, decoded flags and error code, stack dump, backtrace)
- [x] **Task-gate `#DF`:** double faults switch to their own TSS and stack, and the registers are recovered from the interrupted task's saved state
- [x] Press `R` on the panic screen to reboot (works in both keyboard modes)
- [x] Nested-fault guard: if the panic code itself faults, it prints one line and waits for `R` instead of recursing
- [x] `crash` shell command to trigger each exception for testing

## Demo

`little-boot` boots into a terminal running directly in 32-bit protected mode:

```text
  littleboot » info

  OS           Little Boot 0.3
  Mode         32-bit protected mode, flat memory
  CPU          GenuineIntel
  Memory       128 MB
  Stage 2      17599 bytes, loaded at 0x8000
  Display      VGA text 80x25, 16 colours
  C++ kernel   running (entry at 0x00020000)
  Serial       COM1 115200 8N1 (polled)
  Symbols      488 entries (for backtraces)

  littleboot » echo Hello World!
  Hello World!

  littleboot » slog hello from the shell
```

The last command appears on the serial port (`make run` shows it in your terminal):

```text
[kernel] Little Boot C++ kernel entered (kmain)
[kernel] symbol table: 488 entries
[kernel] hooks installed, interrupts on, starting shell
[shell] hello from the shell
```

When the CPU raises an exception, the terminal is replaced by a diagnostic screen. Page 1 shows the registers and a one-line trace:

<p align="center">
  <img src="docs/screenshot.png" alt="Panic screen after a general protection fault" width="720">
</p>

and the serial port gets the full report, for example after `crash cpp`:

```text
=== KERNEL PANIC =======================================================
#DE  Divide Error   vector 0
EIP=0002008C  <lb::crash_level3+0x1C>  EFLAGS=00000216 [PF AF IF] IOPL=0
---- backtrace ---------------------------------------------------------
#0  0002008C  lb::crash_level3+0x1C                 [pc]
#1  000200A8  lb::crash_level2+0x8                  [fp]
#2  000200B8  lb::crash_level1+0x8                  [fp]
#3  000200C8  kernel_crash_test+0x8                 [fp]
#4  00009233  crash_cpp+0x11                        [fp]
#5  00008C8F  shell_execute+0x6E                    [scan]
#6  000089A4  shell_main+0x25                       [scan]
#7  00020236  kmain+0x166                           [scan]
```

Try it yourself with `crash gp`, `crash deep`, `crash cpp` or `crash df`.

## Commands

| Command | Description |
|---|---|
| `help` | List all commands |
| `clear` | Clear the screen |
| `echo <text>` | Print text |
| `about` | Show the welcome banner |
| `info` | Show system information (CPU, RAM, Stage 2 size, C++ kernel, serial, symbols) |
| `date` | Show the date and time from the real-time clock |
| `ticks` | Display the PIT timer tick count |
| `irqs` | Display hardware interrupt statistics |
| `kbmode irq` | Enable interrupt-driven keyboard input |
| `kbmode poll` | Switch back to polling keyboard input |
| `color <0-F>` | Set the text colour (see `colors`) |
| `colors` | Show the colour palette |
| `slog <text>` | Write a line to the serial port (via the C++ kernel) |
| `crash <type>` | Deliberately raise a CPU exception to test the panic screen |
| `reboot` | Restart the machine |
| `halt` | Stop the CPU |

### `crash` types

| Type | Exception |
|---|---|
| `div` | `#DE` divide by zero |
| `ud` | `#UD` invalid opcode (`UD2`) |
| `gp` | `#GP` load a selector beyond the GDT limit |
| `bp` | `#BP` breakpoint (`INT3`) |
| `of` | `#OF` overflow (`INTO`) |
| `br` | `#BR` `BOUND` range exceeded |
| `nm` | `#NM` FPU instruction with `CR0.TS` set |
| `int` | Unexpected software interrupt (`INT 0x80`) |
| `deep` | `#UD` three assembly calls deep (backtrace demo) |
| `cpp` | `#DE` three C++ calls deep (frame-pointer backtrace demo) |
| `df` | `#DF`: corrupts the `#GP` gate, then raises a `#GP` (task-gate demo) |

None of these return. Press `R` on the panic screen to reboot.

### Panic screen keys

| Key | Action |
|---|---|
| **R** | Reboot |
| **TAB** | Switch between page 1 and page 2 |
| **1** / **2** | Go to page 1 (registers) / page 2 (stack dump and backtrace) |

### Keyboard shortcuts

| Key | Action |
|---|---|
| **Backspace** | Delete the last typed character |
| **Enter** | Run the current command |
| **↑** | Recall the last command |
| **↓** / **Ctrl+U** | Clear the current line |
| **Ctrl+C** | Cancel the current line |
| **Ctrl+L** | Clear the screen |

## Tech Stack

| Tool | Purpose |
|---|---|
| [NASM](https://www.nasm.us/) | Assembler (boot code, drivers, shell, crash path) |
| GCC / G++ (`-m32`, freestanding C++20) | C++ kernel |
| GNU `ld` / `objcopy` | Linking the kernel and producing the flat binary |
| Python 3 | Build-time symbol table generator (`tools/mksyms.py`) |
| [QEMU](https://www.qemu.org/) | x86 emulation and testing |
| GNU Make | Build automation |
| x86 Assembly | Low-level implementation |

## Getting Started

### Requirements

On Ubuntu:

```bash
sudo apt update
sudo apt install nasm qemu-system-x86 make g++ g++-multilib python3
```

`g++-multilib` provides the 32-bit C++ headers needed for `-m32`. If the install reports `404 Not Found`, run `sudo apt update` first: the package index is out of date.

### Clone the repository

```bash
git clone https://github.com/yaminmusleh/Little-Boot.git little-boot
cd little-boot
```

### Build

```bash
make
```

### Run

```bash
make run
```

The bootloader runs inside a QEMU virtual machine. The serial port is connected to your terminal (`-serial stdio`), so the kernel log and crash reports appear there.

### Debug

```bash
make debug
```

Runs QEMU with `-no-reboot` and logs CPU exceptions to `build/qemu.log`. If the machine encounters a triple fault, QEMU stops instead of repeatedly rebooting, making it easier to investigate what went wrong.

### Clean generated files

```bash
make clean
```

## Project Structure

```text
little-boot/
├── src/
│   ├── boot.asm             # Stage 1 bootloader (512-byte boot sector)
│   ├── stage2.asm           # Stage 2: real mode -> protected mode, GDT
│   ├── entry.asm            # Kernel entry point (assembly side), BootInfo
│   ├── tss.asm              # TSS descriptors and the #DF task gate
│   ├── idt.asm              # Interrupt Descriptor Table
│   ├── exceptions.asm       # CPU exception stubs, register capture, panic page 1
│   ├── exception_frame.hpp  # C++ view of the exception frame
│   ├── pic.asm              # PIC remapping, masking and EOI
│   ├── irq.asm              # IRQ stubs, dispatcher and handler management
│   ├── pit.asm              # PIT timer, ticks and uptime
│   ├── terminal.asm         # VGA text driver and terminal interface
│   ├── keyboard.asm         # PS/2 keyboard driver (polling and IRQ modes)
│   ├── shell.asm            # Shell, line editor and commands
│   ├── crt0.asm             # C++ start-up: .bss, constructors, call kmain
│   ├── kernel.ld            # Linker script for the C++ kernel (0x20000)
│   ├── boot_info.hpp        # BootInfo struct and the physical memory map
│   ├── kmain.cpp            # C++ kernel entry point
│   ├── serial.hpp/.cpp      # COM1 driver
│   ├── symbols.hpp/.cpp     # Symbol table lookup
│   ├── backtrace.hpp/.cpp   # Stack scan and frame-pointer backtrace
│   ├── crash_report.hpp/.cpp# Serial crash report, exception names, decoding
│   ├── panic_page.cpp       # Panic page 2 and the page 1 trace strip
│   ├── fmt.hpp, io.hpp      # Tiny formatter and port I/O helpers
│   └── runtime.cpp          # memcpy/memset/memmove/memcmp
├── tools/
│   ├── mksyms.py            # Builds the symbol table from the NASM map and nm
│   └── qtest.py             # Optional headless QEMU test harness
├── docs/
│   ├── screenshot.png
│   └── screenshot2.png
├── build/                   # Generated binaries and disk images
├── Makefile                 # Build and run automation
└── README.md
```

If you add a new `%include` to `stage2.asm`, add the file to `STAGE2_SRC` in the Makefile as well. If you add a C++ file, add it to `CXX_SRC`. Otherwise `make` will not notice when it changes.

## Memory Map

Flat memory, no paging yet. Addresses are fixed and shared between the assembly and C++ sides (`src/boot_info.hpp`, `src/entry.asm`, `src/kernel.ld`).

| Address | Contents |
|---|---|
| `0x00007C00` | Stage 1 (boot sector) |
| `0x00008000` | Stage 2 (NASM), up to `0x20000` (96 KB) |
| `0x00020000` | C++ kernel, up to `0x40000` (128 KB) |
| `0x00040000` | Symbol table |
| `0x0007D000` | Panic stack (8 KB, top `0x7F000`) |
| `0x0007F000` | `#DF` task stack (4 KB, top `0x80000`) |
| `0x00090000` | Main kernel stack top (grows down) |
| `0x000B8000` | VGA text memory |

## How It Works

The BIOS loads the first boot sector into memory at `0x7C00` and transfers execution to it.

Stage 1 initializes its segment registers and stack, saves the BIOS boot drive, and uses BIOS disk services (`INT 0x13`) to load the payload into memory at `0x8000`. The payload is Stage 2, the C++ kernel and the symbol table, each padded to a fixed region. The number of sectors to read is generated by the Makefile. The destination is tracked as a segment that advances by `0x20` per sector, so the payload can grow past 64 KB.

Stage 2 starts in 16-bit real mode. It enables the A20 line, loads the GDT, sets the `PE` bit in `CR0`, and far-jumps into 32-bit protected mode. From there, it sets up flat data segments and a stack and jumps to the kernel entry point.

### Kernel entry and the C++ kernel

`entry.asm` brings up the CPU-level pieces in a fixed order (TSS, IDT, PIC, PIT, terminal), zeroes a part of the stack so later C++ frames start clean, fills in a `BootInfo` struct and calls `_start` at `0x20000`. `crt0.asm` clears `.bss`, runs global constructors and calls `kmain()`.

`kmain()` initialises the serial port and the symbol table, then publishes function pointers (crash report, panic page, serial log, trace strip, crash test) into `BootInfo` and sets `kernel_ready`. Only then does it enable interrupts and call the assembly shell. The assembly crash path calls those hooks only if `kernel_ready` is set, so a broken or missing C++ kernel cannot take the panic screen down with it. Neither side needs the other's symbol addresses.

### Interrupt architecture

The project supports hardware interrupts through the 8259 Programmable Interrupt Controller and a runtime-initialized Interrupt Descriptor Table.

The PIC is remapped so hardware IRQs use interrupt vectors 32–47, avoiding the CPU's exception vector range. IRQ stubs pass control to a shared dispatcher, which tracks interrupt counts and calls registered handlers. The dispatcher also handles EOI signaling and spurious IRQ detection.

The Programmable Interval Timer is configured to generate interrupts at approximately 100 Hz. Its handler updates a 64-bit tick counter, providing a foundation for uptime tracking and future time-related functionality.

### Exception handling

CPU exceptions (vectors 0–31) and unexpected interrupts (vectors 48–255) are handled by `exceptions.asm`.

Each vector has a small stub. Vectors where the CPU pushes no error code push a dummy `0`, so every exception produces the same stack layout. A shared routine then saves the general registers, segment registers and control registers on top of what the CPU already pushed. The result is one frame, laid out as a C++ struct, that describes the machine at the moment of the fault. Since same-privilege exceptions do not push `ESP`, the stub works out the fault-time `ESP` itself.

The panic then switches to its own stack, reloads the kernel data segments and draws page 1 of the panic screen. It writes directly to VGA memory with its own cursor and never goes through the terminal code, so a fault inside the terminal cannot corrupt the report. Page 1 shows the exception name, vector, decoded error code, registers, `EFLAGS` bits, the bytes at `EIP` and a one-line call trace. If the C++ kernel is running, a full report is also written to the serial port, and page 2 (stack dump and backtrace) is available with `TAB`. All exceptions are currently fatal: interrupts stay off, and pressing `R` reboots.

### Backtraces

The assembly code uses `EBP` as an ordinary register, so a plain frame-pointer walk would not work. Instead the backtrace scans the stack upwards from the fault-time `ESP` and accepts a word as a return address only if it points into code and the bytes just before it decode as a `CALL`. Words that sit exactly in an `EBP` chain slot (C++ code, built with frame pointers) are marked `fp`; the rest are `scan`, which is a well-informed guess. Return addresses are resolved through the call site, so a call that is the last instruction of a function is attributed to the right function. Stale return addresses left in uninitialised stack slots can still show up as false `scan` frames.

Names come from a symbol table generated at build time by `tools/mksyms.py`, which combines the NASM map file (assembly labels) and `nm` output (C++ functions).

### Double faults

A double fault (`#DF`, vector 8) is a task gate. When the CPU cannot deliver an exception, it switches in hardware to a separate TSS with its own stack, so the handler starts from known-good state regardless of what the faulting code left behind. The registers shown are the state saved in the interrupted task's TSS; the first exception is not recorded by the CPU. Because memory is flat and unpaged, a double fault currently happens from things like a corrupted IDT gate or a bad selector (`crash df` demonstrates this); a bad stack pointer will become another cause once paging exists.

### Keyboard input

The PS/2 keyboard driver supports two input modes:

- **Polling mode:** Reads keyboard data directly from the PS/2 controller.
- **IRQ mode:** Receives keyboard input through IRQ1 and stores scancodes in a ring buffer.

The shell command `kbmode` allows switching between these modes at runtime. Polling remains the default mode.

### Boot Process

1. BIOS initializes the hardware.
2. BIOS loads the boot sector into memory at `0x7C00`.
3. Stage 1 initializes the execution environment.
4. Stage 1 loads the payload (Stage 2, C++ kernel, symbol table) from disk using `INT 0x13`.
5. The payload is loaded into memory starting at `0x8000`.
6. Stage 1 transfers control to Stage 2.
7. Stage 2 enables A20, loads the GDT, and switches to 32-bit protected mode.
8. `kernel_entry` loads the task register and builds the IDT with CPU exception gates (0–31), the `#DF` task gate and hardware interrupt gates (32–47).
9. The PIC is remapped, the PIT timer is configured and the VGA terminal is initialized.
10. The C++ kernel starts (`crt0` then `kmain`), initialises serial and symbols, and publishes its hooks.
11. Hardware interrupts are enabled and the shell starts, accepting keyboard input.

## Learning Roadmap

The goal is to incrementally develop this project into a minimal operating system.

- [x] Stage 1 — Basic boot sector
- [x] Stage 2 — Second-stage loader
- [x] Disk I/O — Load Stage 2 from disk
- [x] Multi-sector loading
- [x] Improved disk error handling and retries
- [x] Global Descriptor Table (GDT)
- [x] Transition to 32-bit protected mode
- [x] VGA text-mode terminal driver
- [x] Basic shell — Keyboard input and command handling
- [x] Input editing improvements
- [x] PS/2 keyboard driver (polling)
- [x] Interrupt Descriptor Table (IDT) initialization
- [x] PIC remapping and hardware IRQ handling
- [x] IRQ registration, dispatching and masking
- [x] PIT timer and uptime tracking
- [x] Interrupt-driven keyboard input
- [x] CPU exception handling and diagnostic screen
- [x] Register-state capture and crash diagnostics (stack dump, backtrace, serial logging, task-gate `#DF`)
- [x] Kernel entry point
- [ ] C++ kernel (started: `kmain`, serial, symbols and crash reporting are C++; terminal, keyboard, timer and shell are still assembly)
- [ ] Memory management
- [ ] Basic operating system functionality

## Safety

This project is currently tested using QEMU virtual machines.

**Do not write the bootloader directly to your physical disk or USB device unless you understand the risks.** Boot-sector operations can overwrite existing boot information and potentially make a device unbootable.

## Why?

The purpose of this project is to understand low-level computing by building rather than relying on abstractions.

From BIOS execution and CPU registers to disk loading, protected mode, interrupt handling, timers, keyboard input, CPU exceptions, crash diagnostics, and eventually kernel development, the aim is to understand the foundations of an operating system one step at a time.

---

*Built from scratch. Booted one step at a time.*
