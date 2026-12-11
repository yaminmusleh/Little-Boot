# `little-boot`

<p align="center">

**A tiny x86 bootloader evolving into a minimal operating system.**

Exploring BIOS boot, disk I/O, protected mode, hardware interrupts, CPU exceptions, and the fundamentals of operating system development.

</p>

<p align="center">
  <img src="docs/screenshot2.png" alt="little-boot terminal running in QEMU" width="720">
</p>

---

## About

`little-boot` is a small x86 project written from scratch in NASM assembly. It explores what happens when a computer boots, how the BIOS interacts with the CPU, and how software can run before an operating system exists.

What started as a 512-byte boot sector has evolved into a two-stage bootloader that enters a **32-bit protected-mode environment** and launches an interactive terminal.

Stage 1 is loaded by the BIOS and reads Stage 2 from disk. Stage 2 enables the A20 line, loads a Global Descriptor Table, switches the CPU into protected mode, initializes the Interrupt Descriptor Table (CPU exceptions and hardware IRQs), remaps the Programmable Interrupt Controller, and configures the Programmable Interval Timer.

The result is a small environment with its own VGA text terminal, PS/2 keyboard driver, hardware interrupt handling, timer, CPU exception handling with a crash diagnostic screen, and an interactive shell. No BIOS services are used once protected mode is entered.

The project is developed and tested using QEMU, with the long-term goal of evolving it into a minimal operating system.

## Current Features

**Boot process (16-bit real mode)**

- [x] BIOS boot-sector entry and boot signature (`0xAA55`)
- [x] Stack and segment initialization
- [x] Stage 1 bootloader (exactly 512 bytes, verified at build time)
- [x] BIOS disk loading via `INT 0x13` with retries
- [x] Multi-sector loading (Stage 2 size is calculated by the Makefile)
- [x] Stage 2 loaded and executed at `0x8000`
- [x] A20 line enabled
- [x] Global Descriptor Table (flat 4 GB code and data segments)
- [x] Switch to 32-bit protected mode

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
- [x] Uniform exception frame (dummy error code for vectors that push none), laid out as a C++ struct (`src/exception_frame.hpp`)
- [x] Register capture: general registers, segment registers, `EIP`, `EFLAGS`, `CR0`/`CR2`/`CR3`/`CR4`, and the fault-time `ESP`
- [x] Full-screen panic screen drawn straight to VGA, independent of the terminal state
- [x] Exception name and description for every vector
- [x] Error-code decoding: selector index and table for `#GP`/`#SS`/`#NP`/`#TS`, and cause bits plus the `CR2` fault address for `#PF`
- [x] `EFLAGS` shown bit by bit, plus 16 code bytes at `EIP`
- [x] Press `R` on the panic screen to reboot (works in both keyboard modes)
- [x] Nested-fault guard: if the panic code itself faults, it prints one line and halts instead of recursing
- [x] `crash` shell command to trigger each exception for testing

## Demo

`little-boot` boots into a terminal running directly in 32-bit protected mode:

```text
  littleboot » info

  OS           Little Boot 0.2
  Mode         32-bit protected mode, flat memory
  CPU          GenuineIntel
  Memory       128 MB
  Stage 2      Loaded at 0x8000
  Display      VGA text 80x25, 16 colours

  littleboot » echo Hello World!
  Hello World!

  littleboot » ticks
  Timer ticks: ...

  littleboot » irqs
  IRQ statistics: ...
```

When the CPU raises an exception, the terminal is replaced by a diagnostic screen:

<p align="center">
  <img src="docs/screenshot.png" alt="Panic screen after a general protection fault" width="720">
</p>

Try it yourself with `crash gp`.

## Commands

| Command | Description |
|---|---|
| `help` | List all commands |
| `clear` | Clear the screen |
| `echo <text>` | Print text |
| `about` | Show the welcome banner |
| `info` | Show system information (CPU, RAM, Stage 2 size) |
| `date` | Show the date and time from the real-time clock |
| `ticks` | Display the PIT timer tick count |
| `irqs` | Display hardware interrupt statistics |
| `kbmode irq` | Enable interrupt-driven keyboard input |
| `kbmode poll` | Switch back to polling keyboard input |
| `color <0-F>` | Set the text colour (see `colors`) |
| `colors` | Show the colour palette |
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

None of these return. Press `R` on the panic screen to reboot.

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
| [NASM](https://www.nasm.us/) | Assembler |
| [QEMU](https://www.qemu.org/) | x86 emulation and testing |
| GNU Make | Build automation |
| x86 Assembly | Low-level implementation |

## Getting Started

### Requirements

On Ubuntu:

```bash
sudo apt update
sudo apt install nasm qemu-system-x86 make
```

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

The bootloader runs inside a QEMU virtual machine.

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
│   ├── stage2.asm           # Stage 2 entry point and initialization
│   ├── idt.asm              # Interrupt Descriptor Table
│   ├── exceptions.asm       # CPU exception stubs, register capture, panic screen
│   ├── exception_frame.hpp  # C++ view of the exception frame
│   ├── pic.asm              # PIC remapping, masking and EOI
│   ├── irq.asm              # IRQ stubs, dispatcher and handler management
│   ├── pit.asm              # PIT timer, ticks and uptime
│   ├── terminal.asm         # VGA text driver and terminal interface
│   ├── keyboard.asm         # PS/2 keyboard driver (polling and IRQ modes)
│   └── shell.asm            # Shell, line editor and commands
├── docs/
│   ├── screenshot.png
│   └── screenshot2.png
├── build/                   # Generated binaries and disk images
├── Makefile                 # Build and run automation
└── README.md
```

If you add a new `%include` to `stage2.asm`, add the file to `STAGE2_SRC` in the Makefile as well. Otherwise `make` will not notice when it changes.

## How It Works

The BIOS loads the first boot sector into memory at `0x7C00` and transfers execution to it.

Stage 1 initializes its segment registers and stack, saves the BIOS boot drive, and uses BIOS disk services (`INT 0x13`) to load Stage 2 into memory at `0x8000`. The number of sectors to read is generated by the Makefile, allowing Stage 2 to grow without manually changing the boot sector.

Stage 2 starts in 16-bit real mode. It enables the A20 line, loads the GDT, sets the `PE` bit in `CR0`, and far-jumps into 32-bit protected mode. From there, it sets up flat data segments and a stack before initializing the system components.

### Interrupt architecture

The project supports hardware interrupts through the 8259 Programmable Interrupt Controller and a runtime-initialized Interrupt Descriptor Table.

The PIC is remapped so hardware IRQs use interrupt vectors 32–47, avoiding the CPU's exception vector range. IRQ stubs pass control to a shared dispatcher, which tracks interrupt counts and calls registered handlers. The dispatcher also handles EOI signaling and spurious IRQ detection.

The Programmable Interval Timer is configured to generate interrupts at approximately 100 Hz. Its handler updates a 64-bit tick counter, providing a foundation for uptime tracking and future time-related functionality.

### Exception handling

CPU exceptions (vectors 0–31) and unexpected interrupts (vectors 48–255) are handled by `exceptions.asm`.

Each vector has a small stub. Vectors where the CPU pushes no error code push a dummy `0`, so every exception produces the same stack layout. A shared routine then saves the general registers, segment registers and control registers on top of what the CPU already pushed. The result is one frame, laid out as a C++ struct, that describes the machine at the moment of the fault. Since same-privilege exceptions do not push `ESP`, the stub works out the fault-time `ESP` itself.

The handler then reloads the kernel data segments and draws a panic screen. It writes directly to VGA memory with its own cursor and never goes through the terminal code, so a fault inside the terminal cannot corrupt the report. The screen shows the exception name, vector, decoded error code, registers, `EFLAGS` bits and the bytes at `EIP`. All exceptions are currently fatal: interrupts stay off, and pressing `R` reboots.

Known limitation: if a fault is caused by a bad stack, the CPU cannot push the exception frame, escalates to a double fault, and triple-faults. Handling this properly needs a task-gate `#DF` handler on its own stack, which is still to do. Use `make debug` to investigate such resets.

### Keyboard input

The PS/2 keyboard driver supports two input modes:

- **Polling mode:** Reads keyboard data directly from the PS/2 controller.
- **IRQ mode:** Receives keyboard input through IRQ1 and stores scancodes in a ring buffer.

The shell command `kbmode` allows switching between these modes at runtime. Polling remains the default mode.

### Boot Process

1. BIOS initializes the hardware.
2. BIOS loads the boot sector into memory at `0x7C00`.
3. Stage 1 initializes the execution environment.
4. Stage 1 loads Stage 2 from disk using `INT 0x13`.
5. Stage 2 is loaded into memory at `0x8000`.
6. Stage 1 transfers control to Stage 2.
7. Stage 2 enables A20, loads the GDT, and switches to 32-bit protected mode.
8. The IDT is initialized with CPU exception gates (0–31) and hardware interrupt gates (32–47).
9. The PIC is remapped and the PIT timer is configured.
10. The VGA terminal is initialized and hardware interrupts are enabled.
11. The shell starts and accepts keyboard input.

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
- [ ] Register-state capture and crash diagnostics (stack dump, backtrace, serial logging, task-gate `#DF`)
- [ ] Kernel entry point
- [ ] C++ kernel
- [ ] Memory management
- [ ] Basic operating system functionality

## Safety

This project is currently tested using QEMU virtual machines.

**Do not write the bootloader directly to your physical disk or USB device unless you understand the risks.** Boot-sector operations can overwrite existing boot information and potentially make a device unbootable.

## Why?

The purpose of this project is to understand low-level computing by building rather than relying on abstractions.

From BIOS execution and CPU registers to disk loading, protected mode, interrupt handling, timers, keyboard input, CPU exceptions, and eventually kernel development, the aim is to understand the foundations of an operating system one step at a time.

---

*Built from scratch. Booted one step at a time.*
