ASM = nasm
EMU = qemu-system-i386

STAGE1 = build/boot.bin
STAGE2 = build/stage2.bin
IMG = build/disk.img

.PHONY: all run clean

all: $(IMG)

build:
	mkdir -p build

$(STAGE1): src/boot.asm | build
	$(ASM) -f bin src/boot.asm -o $(STAGE1)
	@test "$$(stat -c%s $(STAGE1))" -eq 512 || \
		(echo "Stage 1 must be 512 bytes"; exit 1)

$(STAGE2): src/stage2.asm | build
	$(ASM) -f bin src/stage2.asm -o $(STAGE2)
	@test "$$(stat -c%s $(STAGE2))" -le 1024 || \
		(echo "Stage 2 exceeds the 2-sector limit"; exit 1)


$(IMG): $(STAGE1) $(STAGE2)
	dd if=/dev/zero of=$(IMG) bs=512 count=2880
	dd if=$(STAGE1) of=$(IMG) conv=notrunc
	dd if=$(STAGE2) of=$(IMG) bs=512 seek=1 conv=notrunc


run: $(IMG)
	$(EMU) -drive format=raw,file=$(IMG)

clean:
	rm -rf build
