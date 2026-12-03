# `little-boot`

<p align="center">

**A tiny x86 bootloader built from scratch.**

Exploring BIOS boot, 16-bit assembly, disk I/O, and the fundamentals of operating system development.

</p>

---

## About

`little-boot` is a small x86 bootloader written from scratch using NASM assembly. The project is an exploration of what happens when a computer boots, how the BIOS interacts with the CPU, and how software can run before an operating system exists.

What started as a 512-byte boot sector has evolved into a two-stage bootloader with an interactive command-line shell. Stage 1 is loaded by the BIOS, loads Stage 2 from disk, and transfers execution to it. Stage 2 provides keyboard input, basic command handling, and BIOS-based screen interaction.

The project is developed and tested using QEMU, with the long-term goal of evolving it into a minimal operating system.

## Current Features

- [x] 16-bit x86 assembly
- [x] BIOS boot-sector entry
- [x] Stage 1 bootloader (512 bytes)
- [x] Stack and segment initialization
- [x] Boot signature (`0xAA55`)
- [x] BIOS disk loading via `INT 0x13`
- [x] Loading and executing Stage 2 at `0x8000`
- [x] Screen clearing via BIOS video interrupt `0x10`
- [x] Character output using BIOS teletype service
- [x] Keyboard input using BIOS interrupt `0x16`
- [x] Input buffer (64 bytes)
- [x] Backspace handling
- [x] Enter handling
- [x] `help` command
- [x] `clear` command
- [x] `echo` command
- [x] Unknown-command feedback
- [x] ESC to halt execution
- [x] QEMU-based testing

## Demo

`little-boot` boots into a small interactive shell running directly in 16-bit real mode.

```text
Little Boot Shell
Type help for commands. ESC to halt.
> help
Commands:
  help - show commands
  clear - clear screen
  echo  - print text
> echo Hello world
Hello world
```

<sub>Demo output is illustrative of the intended shell behavior; verify the commands in QEMU before using this as a recorded demo.</sub>

## Commands

| Command | Description |
|---|---|
| `help` | Displays available commands |
| `clear` | Clears the screen |
| `echo <text>` | Prints text to the screen |
| `ESC` | Halts execution |

Additional keyboard functionality:

- **Backspace** — removes the last typed character.
- **Enter** — submits the current input.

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

### Clean generated files

```bash
make clean
```

## Project Structure

```text
little-boot/
├── src/
│   ├── boot.asm       # Stage 1 bootloader
│   └── stage2.asm    # Stage 2 and shell
├── docs/
├── build/             # Generated binaries and disk images
├── Makefile           # Build and run automation
└── README.md
```

## How It Works

The BIOS loads the first boot sector into memory at `0x7C00` and transfers execution to it.

Stage 1 initializes its segment registers and stack, saves the BIOS boot drive, and uses BIOS disk services (`INT 0x13`) to load Stage 2 into memory at `0x8000`.

After a successful disk read, Stage 1 transfers execution to Stage 2. Stage 2 initializes its own execution environment and uses BIOS video and keyboard interrupts to provide an interactive shell.

### Boot Process

1. BIOS initializes the hardware.
2. BIOS loads the boot sector into memory at `0x7C00`.
3. Stage 1 initializes the execution environment.
4. Stage 1 loads Stage 2 from disk using `INT 0x13`.
5. Stage 2 is loaded into memory at `0x8000`.
6. Stage 1 transfers control to Stage 2.
7. Stage 2 initializes the shell.
8. BIOS keyboard and video interrupts provide basic user interaction.

## Learning Roadmap

The goal is to incrementally develop this project into a minimal operating system.

- [x] Stage 1 — Basic boot sector
- [x] Stage 2 — Second-stage loader
- [x] Disk I/O — Load Stage 2 from disk
- [x] Basic shell — Keyboard input and command handling
- [x] Multi-sector loading
- [x] Improved disk error handling and retries
- [ ] Input editing improvements
- [ ] Global Descriptor Table (GDT)
- [ ] Transition to 32-bit protected mode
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
