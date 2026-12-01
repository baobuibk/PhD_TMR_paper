OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
 ITCM (rx) : ORIGIN = 0x80000000, LENGTH = 64K
 DTCM (rw) : ORIGIN = 0x90000100, LENGTH = 0xFE00
}
SECTIONS {
 .text : { KEEP(*(.text.init)) *(.text .text.*) *(.rodata .rodata.*) } > ITCM
 .data : { *(.data .data.*) *(.sdata .sdata.*) } > DTCM AT > ITCM
 .bss (NOLOAD) : { *(.bss .bss.*) *(.sbss .sbss.*) *(COMMON) } > DTCM
 /* This reference service uses stack-local state and explicitly initialized RAM. */
 ASSERT(SIZEOF(.data) == 0, "IPC startup does not copy initialized data")
 ASSERT(SIZEOF(.bss) == 0, "IPC startup does not clear BSS")
}
