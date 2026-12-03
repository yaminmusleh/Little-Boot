
ASM = nasm
EMU = qemu-system-i386

STAGE1 = build/boot.bin
STAGE2 = build/stage2.bin
IMG = build/disk.img
SIZE_INC = build/stage2_size.inc

.PHONY: all run clean

all: $(IMG)

build:
	mkdir -p build

$(STAGE2): src/stage2.asm | build
	$(ASM) -f bin $< -o $@

$(SIZE_INC): $(STAGE2) | build
	@size=$$(stat -c%s $(STAGE2)); \
	sectors=$$(( (size + 511) / 512 )); \
	if [ "$$sectors" -lt 1 ]; then sectors=1; fi; \
	if [ "$$sectors" -gt 17 ]; then \
		echo "Stage 2 is too large for this loader (maximum 17 sectors)"; \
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

clean:
	rm -rf build
