MEMORY { ROM (rx) : ORIGIN = 0x00000000, LENGTH = 64K
         RAM (rwx): ORIGIN = 0x20000000, LENGTH = 64K }
_estack = 0x20001000;
SECTIONS {
  .text : { KEEP(*(.vectors)) *(.text*) *(.rodata*) . = ALIGN(4); } > ROM
  _sidata = LOADADDR(.data);
  .data : { _sdata = .; *(.data*) . = ALIGN(4); _edata = .; } > RAM AT > ROM
  .bss  : { _sbss = .; *(.bss*) *(COMMON) . = ALIGN(4); _ebss = .; } > RAM
}
