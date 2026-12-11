#!/bin/sh
# 34FD build: boot sector + kernel -> 1.44MB floppy image.
# Usage: bash build.sh   (needs nasm)
set -eu
cd "$(dirname "$0")"

nasm -f bin -o kernel.bin kernel.asm
ksize=$(wc -c < kernel.bin | tr -d ' ')
sectors=$(( (ksize + 511) / 512 ))

# boot sector reads exactly this many sectors, so the kernel
# can grow without editing boot.asm
nasm -f bin -DKERNEL_SECTORS="$sectors" -o boot.bin boot.asm

dd if=/dev/zero of=34fd.img bs=512 count=2880 2>/dev/null
dd if=boot.bin   of=34fd.img bs=512 count=1 seek=0 conv=notrunc 2>/dev/null
dd if=kernel.bin of=34fd.img bs=512 seek=1 conv=notrunc 2>/dev/null

echo "kernel.bin: $ksize bytes ($sectors sectors)"
echo "34fd.img:   $(wc -c < 34fd.img | tr -d ' ') bytes"
