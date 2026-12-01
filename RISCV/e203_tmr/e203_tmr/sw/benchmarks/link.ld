OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS {
 . = 0x80000000;
 .text : { *(.text.init) *(.text*) }
 .rodata : { *(.rodata*) }
 .data : { *(.data*) *(.sdata*) }
 .bss : { *(.bss*) *(.sbss*) *(COMMON) }
 ASSERT(. < 0x8000e000, "benchmark exceeds program region")
 . = 0x8000e000;
 .bench_config : { *(.bench_config) }
 . = 0x8000f000;
 .signature : { begin_signature = .; KEEP(*(.signature)) end_signature = .; }
 ASSERT(. <= 0x80010000, "signature exceeds ITCM")
 _stack_top = 0x9000fff0;
}
