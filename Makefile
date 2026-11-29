ASM = nasm
EMU = qemu-system-i386

SRC = src/boot.asm
BIN = build/boot.bin
IMG = build/disk.img

.PHONY: all run clean

all: $(IMG)

build:
	mkdir -p build

$(BIN): $(SRC) | build
	$(ASM) -f bin $(SRC) -o $(BIN)
	@test "$$(stat -c%s $(BIN))" -eq 512 || \
		(echo "Boot sector must be 512 bytes"; exit 1)

$(IMG): $(BIN)
	dd if=/dev/zero of=$(IMG) bs=512 count=2880
	dd if=$(BIN) of=$(IMG) conv=notrunc

run: $(IMG)
	$(EMU) -drive format=raw,file=$(IMG)

clean:
	rm -rf build
