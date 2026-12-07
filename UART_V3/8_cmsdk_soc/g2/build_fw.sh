#!/bin/sh
# Cortex-M0 firmware build : arm-none-eabi-gcc (13.2) -> hello.hex (1 byte / line, little-endian)
# tb_cmsdk_mcu.v loads "hello.hex" into the AHB ROM with $readmemh
set -e
arm-none-eabi-gcc -mcpu=cortex-m0 -mthumb -Os -ffreestanding -nostdlib -Wall \
    -T v3_test.ld v3_test.c -o v3_test.elf -lgcc
arm-none-eabi-size v3_test.elf
arm-none-eabi-objcopy -O binary v3_test.elf v3_test.bin
od -An -v -tx1 -w1 v3_test.bin | tr -d ' ' | tr 'a-f' 'A-F' > hello.hex
wc -l hello.hex
