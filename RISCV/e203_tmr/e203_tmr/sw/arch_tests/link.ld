OUTPUT_ARCH(riscv)
ENTRY(rvtest_entry_point)
SECTIONS {
  . = 0x80000000;
  .text.init : { KEEP(*(.text.init)) }
  .text ALIGN(4) : { *(.text .text.*) }
  .rodata ALIGN(4) : { *(.rodata .rodata.*) }
  .data ALIGN(16) : { *(.data .data.*) }
  .signature ALIGN(16) : { *(.signature) }
  .bss ALIGN(4) : { *(.bss .bss.*) *(COMMON) }
  _end = .;
  _start = rvtest_entry_point;
  ASSERT(rvtest_entry_point == 0x80000000, "wrong E203 boot address")
  ASSERT(_end <= 0x80010000, "architectural test exceeds 64 KiB ITCM")
}
