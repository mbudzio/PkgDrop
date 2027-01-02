PHDRS { all PT_LOAD FLAGS(5); dyn PT_DYNAMIC; }
SECTIONS {
  . = 0;
  .text : { *(.text.start) *(.text .text.*) *(.rodata .rodata.*) } : all
  .data : { *(.data .data.* .bss .bss.* COMMON) } : all
  .dynamic : { *(.dynamic) } : all : dyn
  ASSERT(SIZEOF(.data) == 0, "the .bin build can't have writable data")
  ASSERT(_start == 0, "the .bin build must start at its first byte")
  /DISCARD/ : { *(.comment) *(.eh_frame*) *(.note*) }
}
