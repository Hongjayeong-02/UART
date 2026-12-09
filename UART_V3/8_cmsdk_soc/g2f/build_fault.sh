#!/bin/sh
# G2F firmware : arm-none-eabi-gcc 13.2 -> hello.hex (tb_cmsdk_mcu.v loads "hello.hex")
set -e
arm-none-eabi-gcc -mcpu=cortex-m0 -mthumb -Os -ffreestanding -nostdlib -Wall \
    -T v3_fault.ld v3_fault.c -o v3_fault.elf -lgcc
arm-none-eabi-size v3_fault.elf
arm-none-eabi-objcopy -O binary v3_fault.elf v3_fault.bin
od -An -v -tx1 -w1 v3_fault.bin | tr -d ' ' | tr 'a-f' 'A-F' > hello.hex
arm-none-eabi-objdump -d v3_fault.elf > v3_fault.dis
wc -l hello.hex
