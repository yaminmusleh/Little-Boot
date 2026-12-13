ASM = nasm
CXX = g++
LD  = ld
EMU = qemu-system-i386

# ---------------------------------------------------------------------
#  Disk layout (sector 0 = stage 1, everything else is one payload that
#  stage 1 loads in one go to 0x8000):
#
#    0x08000  stage 2 (NASM, flat binary)   padded to 0x18000 bytes  (96 KB)
#    0x20000  C++ kernel (kernel.bin)       padded to 0x20000 bytes (128 KB)
#    0x40000  symbol table (symbols.bin)
#
#  The addresses are fixed (src/boot_info.hpp, src/entry.asm, src/kernel.ld),
#  so the assembly and C++ sides never need each other's symbol addresses:
#  the C++ kernel publishes its entry points in the BootInfo struct instead.
# ---------------------------------------------------------------------
STAGE1_BIN   = build/boot.bin
STAGE2_BIN   = build/stage2.bin
STAGE2_MAP   = build/stage2.map
KERNEL_ELF   = build/kernel.elf
KERNEL_BIN   = build/kernel.bin
SYMBOLS_BIN  = build/symbols.bin
PAYLOAD_BIN  = build/payload.bin
SIZE_INC     = build/payload_size.inc
IMG          = build/disk.img

# 0x18000: 0x8000 .. 0x20000
STAGE2_MAX = 98304
# 0x20000: 0x20000 .. 0x40000
KERNEL_MAX = 131072
# 0x30000: 0x40000 .. 0x70000 (panic stacks start at 0x7D000)
SYMBOLS_MAX = 196608
# payload must stay below 0x70000
MAX_SECTORS = 768

# Everything that ends up inside stage2.bin. If you add a new
# %include to stage2.asm, add the file here too, otherwise
# `make` will not notice when it changes.
STAGE2_SRC = src/stage2.asm src/entry.asm src/tss.asm src/terminal.asm src/keyboard.asm \
             src/shell.asm src/idt.asm src/exceptions.asm src/pic.asm src/irq.asm src/pit.asm

# C++ kernel
CXX_SRC  = src/kmain.cpp src/serial.cpp src/symbols.cpp src/backtrace.cpp \
           src/crash_report.cpp src/panic_page.cpp src/runtime.cpp
CXX_OBJ  = $(CXX_SRC:src/%.cpp=build/%.o)
CXX_DEP  = $(CXX_OBJ:.o=.d)
CRT0_OBJ = build/crt0.o

# Freestanding 32-bit C++: no libc, no exceptions/RTTI, no SSE (the CPU is not set up
# for it), frame pointers kept and no tail calls so backtraces stay readable.
CXXFLAGS = -m32 -std=c++20 -O2 -Wall -Wextra -Isrc -MMD -MP \
           -ffreestanding -fno-exceptions -fno-rtti -fno-pic -fno-pie \
           -fno-stack-protector -fno-asynchronous-unwind-tables \
           -fno-omit-frame-pointer -fno-optimize-sibling-calls \
           -fno-threadsafe-statics -fno-use-cxa-atexit \
           -mno-sse -mno-mmx -mno-80387 -march=i586 -mpreferred-stack-boundary=2

LD_QUIET = $(shell $(LD) --help 2>/dev/null | grep -q no-warn-rwx-segments && echo --no-warn-rwx-segments)
LDFLAGS  = -m elf_i386 -nostdlib -z noexecstack $(LD_QUIET)

QEMU_FLAGS = -drive format=raw,file=$(IMG) -serial stdio

.PHONY: all run debug clean

all: $(IMG)

build:
	mkdir -p build

# ---- C++ kernel -----------------------------------------------------
build/%.o: src/%.cpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(CRT0_OBJ): src/crt0.asm | build
	$(ASM) -f elf32 $< -o $@

$(KERNEL_ELF): $(CRT0_OBJ) $(CXX_OBJ) src/kernel.ld
	$(LD) $(LDFLAGS) -T src/kernel.ld -o $@ $(CRT0_OBJ) $(CXX_OBJ)

$(KERNEL_BIN): $(KERNEL_ELF)
	objcopy -O binary $< $@
	@size=$$(stat -c%s $@); \
	echo "C++ kernel: $$size bytes (limit $(KERNEL_MAX))"; \
	if [ "$$size" -gt $(KERNEL_MAX) ]; then echo "Kernel too big"; exit 1; fi

# ---- stage 2 (assembly) ----------------------------------------------
# The NASM map file (labels + addresses) is a by-product; it feeds the symbol table.
$(STAGE2_BIN): $(STAGE2_SRC) | build
	$(ASM) -f bin $< -o $@
	@size=$$(stat -c%s $@); \
	echo "Stage 2: $$size bytes (limit $(STAGE2_MAX))"; \
	if [ "$$size" -gt $(STAGE2_MAX) ]; then echo "Stage 2 too big"; exit 1; fi

$(STAGE2_MAP): $(STAGE2_BIN)

# ---- symbol table ----------------------------------------------------
$(SYMBOLS_BIN): $(STAGE2_MAP) $(KERNEL_ELF) tools/mksyms.py
	python3 tools/mksyms.py $(STAGE2_MAP) $(KERNEL_ELF) $@
	@size=$$(stat -c%s $@); \
	if [ "$$size" -gt $(SYMBOLS_MAX) ]; then echo "Symbol table too big"; exit 1; fi

# ---- payload = stage 2 | kernel | symbols, each padded to its region -----
$(PAYLOAD_BIN): $(STAGE2_BIN) $(KERNEL_BIN) $(SYMBOLS_BIN)
	cp $(STAGE2_BIN) $@.tmp && truncate -s $(STAGE2_MAX) $@.tmp
	cat $(KERNEL_BIN) >> $@.tmp && truncate -s $$(( $(STAGE2_MAX) + $(KERNEL_MAX) )) $@.tmp
	cat $(SYMBOLS_BIN) >> $@.tmp
	mv $@.tmp $@

$(SIZE_INC): $(PAYLOAD_BIN) | build
	@size=$$(stat -c%s $(PAYLOAD_BIN)); \
	sectors=$$(( (size + 511) / 512 )); \
	if [ "$$sectors" -gt $(MAX_SECTORS) ]; then \
		echo "Payload exceeds the $(MAX_SECTORS)-sector limit"; \
		exit 1; \
	fi; \
	printf 'PAYLOAD_SECTORS equ %s\n' "$$sectors" > $@; \
	echo "Payload: $$size bytes, sectors to load: $$sectors"

# ---- stage 1 ---------------------------------------------------------
$(STAGE1_BIN): src/boot.asm $(SIZE_INC) | build
	$(ASM) -f bin $< -o $@
	@test "$$(stat -c%s $@)" -eq 512 || \
		(echo "Stage 1 must be exactly 512 bytes"; exit 1)

$(IMG): $(STAGE1_BIN) $(PAYLOAD_BIN)
	dd if=/dev/zero of=$@ bs=512 count=2880
	dd if=$(STAGE1_BIN) of=$@ conv=notrunc
	dd if=$(PAYLOAD_BIN) of=$@ bs=512 seek=1 conv=notrunc

# Serial output (crash reports, kernel log, `slog`) appears in this terminal.
run: $(IMG)
	$(EMU) $(QEMU_FLAGS)

# Same as `run`, but QEMU stops instead of rebooting when the CPU
# triple-faults, and logs every interrupt to build/qemu.log. If you
# ever see "Booting from Hard Disk..." in a loop again, use this.
# NOTE: the 100 Hz timer shows up in the log as v=20 about every 10 ms,
# so the log grows quickly. To find real faults, filter it:
#   grep -E 'check_exception|Triple fault|v=0[0-9a-f] ' build/qemu.log
debug: $(IMG)
	$(EMU) $(QEMU_FLAGS) -no-reboot -d int,cpu_reset -D build/qemu.log

clean:
	rm -rf build

-include $(CXX_DEP)