ASM = nasm
EMU = qemu-system-i386

STAGE1   = build/boot.bin
STAGE2   = build/stage2.bin
IMG      = build/disk.img
SIZE_INC = build/stage2_size.inc

# Everything that ends up inside stage2.bin. If you add a new
# %include to stage2.asm, add the file here too, otherwise
# `make` will not notice when it changes.
STAGE2_SRC = src/stage2.asm src/terminal.asm src/keyboard.asm src/shell.asm src/idt.asm src/exceptions.asm src/pic.asm src/irq.asm src/pit.asm

.PHONY: all run debug clean

all: $(IMG)

build:
	mkdir -p build

$(STAGE2): $(STAGE2_SRC) | build
	$(ASM) -f bin $< -o $@

$(SIZE_INC): $(STAGE2) | build
	@size=$$(stat -c%s $(STAGE2)); \
	sectors=$$(( (size + 511) / 512 )); \
	if [ "$$sectors" -lt 1 ]; then sectors=1; fi; \
	if [ "$$sectors" -gt 64 ]; then \
		echo "Stage 2 exceeds the 64-sector limit"; \
		exit 1; \
	fi; \
	printf 'STAGE2_SECTORS equ %s\n' "$$sectors" > $@; \
	echo "Stage 2 size: $$size bytes"; \
	echo "Sectors required: $$sectors"

$(STAGE1): src/boot.asm $(SIZE_INC) | build
	$(ASM) -f bin $< -o $@
	@test "$$(stat -c%s $@)" -eq 512 || \
		(echo "Stage 1 must be exactly 512 bytes"; exit 1)

$(IMG): $(STAGE1) $(STAGE2)
	dd if=/dev/zero of=$@ bs=512 count=2880
	dd if=$(STAGE1) of=$@ conv=notrunc
	dd if=$(STAGE2) of=$@ bs=512 seek=1 conv=notrunc

run: $(IMG)
	$(EMU) -drive format=raw,file=$(IMG)

# Same as `run`, but QEMU stops instead of rebooting when the CPU
# triple-faults, and logs every interrupt to build/qemu.log. If you
# ever see "Booting from Hard Disk..." in a loop again, use this.
# NOTE: the 100 Hz timer shows up in the log as v=20 about every 10 ms,
# so the log grows quickly. To find real faults, filter it:
#   grep -E 'check_exception|Triple fault|v=0[0-9a-f] ' build/qemu.log
debug: $(IMG)
	$(EMU) -drive format=raw,file=$(IMG) -no-reboot -d int,cpu_reset -D build/qemu.log

clean:
	rm -rf build