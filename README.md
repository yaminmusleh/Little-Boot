# `little-boot`

<p align="center">

**A tiny x86 bootloader built from scratch.**

Exploring BIOS boot, disk I/O, protected mode, and the fundamentals of operating system development.

</p>

<p align="center">
  <img src="docs/screenshot.png" alt="little-boot terminal running in QEMU" width="720">
</p>

---

## About

`little-boot` is a small x86 bootloader written from scratch using NASM assembly. The project is an exploration of what happens when a computer boots, how the BIOS interacts with the CPU, and how software can run before an operating system exists.

What started as a 512-byte boot sector has evolved into a two-stage bootloader that drops into a **32-bit protected-mode terminal**. Stage 1 is loaded by the BIOS and reads Stage 2 from disk. Stage 2 enables the A20 line, loads a Global Descriptor Table, switches the CPU into 32-bit protected mode, and starts an interactive shell with its own VGA text driver and PS/2 keyboard driver. No BIOS services are used once protected mode is entered.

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

**Terminal (32-bit protected mode)**

- [x] Direct VGA text-mode output at `0xB8000` (80x25)
- [x] Custom 16-colour palette, with blink disabled so all 16 colours work as backgrounds
- [x] Fixed title bar and status bar with a scrolling terminal area between them
- [x] Hardware cursor tracking
- [x] Polled PS/2 keyboard driver (scancode set 1, Shift, Caps Lock, Ctrl, arrow keys)
- [x] Line editor with a 64-character input buffer, Backspace and one-command history
- [x] Case-insensitive command dispatch
- [x] Hexadecimal and decimal number printing
- [x] Real-time clock (CMOS RTC) and RAM size (CMOS) readout
- [x] CPU vendor readout via `CPUID`
- [x] QEMU-based testing

## Demo

`little-boot` boots into a colourful shell running directly in 32-bit protected mode:

```text
  littleboot » info

  OS           Little Boot 0.2
  Mode         32-bit protected mode, flat memory
  CPU          GenuineIntel
  Memory       128 MB
  Stage 2      4565 bytes, loaded at 0x8000
  Display      VGA text 80x25, 16 colours

  littleboot » echo Hello World!
  Hello World!
```

## Commands

| Command | Description |
|---|---|
| `help` | List all commands |
| `clear` | Clear the screen |
| `echo <text>` | Print text |
| `about` | Show the welcome banner |
| `info` | Show system information (CPU, RAM, Stage 2 size) |
| `date` | Show the date and time from the real-time clock |
| `color <0-F>` | Set the text colour (see `colors`) |
| `colors` | Show the colour palette |
| `reboot` | Restart the machine |
| `halt` | Stop the CPU |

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
| [QEMU](https://www.qemu.org/) | x86 emulation |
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

Runs QEMU with `-no-reboot` and logs every CPU exception to `build/qemu.log`. If the machine ever restarts in a loop (the BIOS keeps printing "Booting from Hard Disk..."), the CPU is triple-faulting. This target stops QEMU at that point instead of rebooting, so you can see what went wrong.

### Clean generated files

```bash
make clean
```

## Project Structure

```text
little-boot/
├── src/
│   ├── boot.asm       # Stage 1 bootloader (512-byte boot sector)
│   ├── stage2.asm     # Stage 2: A20, GDT, protected-mode switch
│   ├── terminal.asm   # VGA text driver: palette, bars, scrolling, cursor, printing
│   ├── keyboard.asm   # Polled PS/2 keyboard driver
│   └── shell.asm      # Shell: banner, prompt, line editor, commands
├── docs/
│   └── screenshot.png
├── build/             # Generated binaries and disk images
├── Makefile           # Build and run automation
└── README.md
```

If you add a new `%include` to `stage2.asm`, add the file to `STAGE2_SRC` in the Makefile as well. Otherwise `make` will not notice when it changes.

## How It Works

The BIOS loads the first boot sector into memory at `0x7C00` and transfers execution to it.

Stage 1 initializes its segment registers and stack, saves the BIOS boot drive, and uses BIOS disk services (`INT 0x13`) to load Stage 2 into memory at `0x8000`. The number of sectors to read is written into `build/stage2_size.inc` by the Makefile, so Stage 2 can grow without editing the boot sector.

Stage 2 starts in 16-bit real mode. It asks the BIOS for 80x25 text mode, enables the A20 line, loads the GDT, sets the `PE` bit in `CR0`, and far-jumps into 32-bit code. From there it sets up flat data segments and a stack, initializes the terminal, and hands control to the shell. Because the BIOS is no longer usable, the terminal writes straight to VGA memory and the keyboard driver polls the PS/2 controller on ports `0x60` and `0x64`.

### Boot Process

1. BIOS initializes the hardware.
2. BIOS loads the boot sector into memory at `0x7C00`.
3. Stage 1 initializes the execution environment.
4. Stage 1 loads Stage 2 from disk using `INT 0x13`.
5. Stage 2 is loaded into memory at `0x8000`.
6. Stage 1 transfers control to Stage 2.
7. Stage 2 enables A20, loads the GDT, and switches to 32-bit protected mode.
8. The terminal driver sets up the VGA palette, cursor and screen layout.
9. The shell starts and reads commands from the PS/2 keyboard.

## Learning Roadmap

The goal is to incrementally develop this project into a minimal operating system.

- [x] Stage 1 — Basic boot sector
- [x] Stage 2 — Second-stage loader
- [x] Disk I/O — Load Stage 2 from disk
- [x] Basic shell — Keyboard input and command handling
- [x] Multi-sector loading
- [x] Improved disk error handling and retries
- [x] Input editing improvements
- [x] Global Descriptor Table (GDT)
- [x] Transition to 32-bit protected mode
- [x] VGA text-mode terminal driver
- [x] PS/2 keyboard driver (polled)
- [ ] Interrupt Descriptor Table (IDT) and exception handlers
- [ ] PIC remapping and interrupt-driven keyboard
- [ ] PIT timer and uptime
- [ ] Kernel entry point
- [ ] C kernel
- [ ] Memory management
- [ ] Basic operating system functionality

## Safety

This project is currently tested using QEMU virtual machines.

**Do not write the bootloader directly to your physical disk or USB device unless you understand the risks.** Boot-sector operations can overwrite existing boot information and potentially make a device unbootable.

## Why?

The purpose of this project is to understand low-level computing by building rather than relying on abstractions.

From BIOS execution and CPU registers to disk loading, keyboard input, memory layout, and kernel development, the aim is to understand the foundations of an operating system one step at a time.

## License

This project is released under the MIT License.

---

*Built from scratch. Booted one step at a time.*
