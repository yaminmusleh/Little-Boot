# `little-boot`

<p align="center">

**A tiny x86 bootloader built from scratch.**

Exploring BIOS boot, 16-bit assembly, and the fundamentals of operating system development.

</p>

---

## About

`little-boot` is a small bare-metal x86 bootloader written in NASM assembly. It is built from scratch to explore what happens when a computer boots, how the BIOS interacts with the CPU, and how software can run before an operating system exists.

The project starts with a 512-byte boot sector, runs in 16-bit real mode, uses BIOS interrupts to manipulate the screen, and prints a message directly after booting in an emulated machine.

This is a learning project that will evolve incrementally toward a minimal operating system.

## Current Features

- [x] 16-bit x86 assembly
- [x] BIOS boot-sector entry
- [x] Stack initialization
- [x] Screen clearing via BIOS interrupt `0x10`
- [x] Cursor positioning
- [x] Character output via BIOS teletype service
- [x] 512-byte boot sector
- [x] Boot signature (`0xAA55`)
- [x] QEMU-based testing
- [x] Keyboard input
- [ ] Second-stage bootloader
- [ ] Disk-sector loading
- [ ] Protected mode
- [ ] Kernel loading

## Demo

The bootloader is designed to run inside QEMU, an x86 emulator.

When booted, it clears the screen and prints a simple message:

```text
Hello from my Ubuntu bootloader!
```

## Tech Stack

| Tool | Purpose |
|---|---|
| [NASM](https://www.nasm.us/) | Assembler |
| [QEMU](https://www.qemu.org/) | x86 emulation |
| GNU Make | Build automation |
| x86 Assembly | Low-level implementation |

## Getting Started

### Requirements

On Ubuntu, install the required tools:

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

The bootloader will run in a QEMU virtual machine.

### Clean generated files

```bash
make clean
```

## Project Structure

```text
little-boot/
├── src/
│   └── boot.asm       # Bootloader source
├── docs/
│   └── boot-notes.md # Notes and learning material
├── build/             # Generated binaries and disk images
├── Makefile           # Build and run automation
└── README.md
```

## How It Works

The bootloader is loaded by the BIOS into memory at physical address `0x7C00`.

The CPU initially executes in 16-bit real mode. The boot sector initializes its segment registers and stack, then uses BIOS video services to clear the screen, position the cursor, and print characters.

The binary is padded to 512 bytes, with the boot signature placed in the final two bytes so it can be recognized as a bootable sector.

### Boot Process

1. BIOS performs its initialization.
2. BIOS loads the boot sector into memory at `0x7C00`.
3. CPU execution transfers to the bootloader.
4. The bootloader initializes its environment.
5. BIOS video interrupts are used to manipulate the display.
6. The bootloader prints a message and halts.

## Learning Roadmap

The goal is to develop this project step by step into a minimal operating system.

- [x] Stage 1 — Basic boot sector
- [ ] Stage 2 — Keyboard input
- [ ] Stage 3 — Bootloader interaction
- [ ] Stage 4 — Disk I/O and second-stage loading
- [ ] Stage 5 — Global Descriptor Table (GDT)
- [ ] Stage 6 — Transition to 32-bit protected mode
- [ ] Stage 7 — Kernel entry point
- [ ] Stage 8 — C kernel
- [ ] Stage 9 — Memory management
- [ ] Stage 10 — Basic operating system functionality

## Safety

The project is currently tested using QEMU virtual machines.

**Do not write the bootloader directly to your physical disk or USB device unless you understand the risks.** Boot-sector operations can overwrite existing boot information and potentially make a device unbootable.

## Why?

The purpose of this project is to learn low-level computing by building rather than relying on abstractions.

From BIOS execution and CPU registers to memory layout and kernel development, the aim is to understand the foundations of an operating system one step at a time.

## License

This project is released under the MIT License.

---

*Built from scratch. Booted one step at a time.*
