ENTRY(_start)
SECTIONS {
 . = 0x1000;
 .text : { *(.text.init) *(.text*) *(.rodata*) }
 /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
 ASSERT(. <= 0x2000, "Discovery ROM firmware exceeds 4 KiB")
}
