ENTRY(_start)
MEMORY {
    rom (rx)  : ORIGIN = 0x08000000, LENGTH = 32M
    iwram (rw): ORIGIN = 0x03000000, LENGTH = 32K - 512
}
SECTIONS {
    .text : { *(.start) *(.text*) *(.rodata*) . = ALIGN(4); } > rom
    __data_load = LOADADDR(.data);
    .data : { __data_start = .; *(.data*) . = ALIGN(4); __data_end = .; } > iwram AT > rom
    .bss (NOLOAD) : { __bss_start = .; *(.bss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > iwram
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.attributes) *(.comment) }
}
