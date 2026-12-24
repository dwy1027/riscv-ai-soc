OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
  SRAM (rwx) : ORIGIN = 0x00000000, LENGTH = 128K
}

SECTIONS
{
  . = 0x00000000;
  .text : {
    KEEP(*(.text.start))
    *(.text*)
  } > SRAM

  .rodata : { *(.rodata*) *(.srodata*) } > SRAM
  .data   : { *(.data*) *(.sdata*) } > SRAM
  .bss    : {
    _bss_start = .;
    *(.bss*) *(.sbss*)
    *(COMMON)
    _bss_end = .;
  } > SRAM

  . = ALIGN(16);
  _end = .;
  _stack_top = ORIGIN(SRAM) + LENGTH(SRAM);
}
