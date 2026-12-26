@ Cartridge header and startup. The logo area is left empty and the checksum is written by header.py.
    .section .start, "ax"
    .arm
    .global _start
_start:
    b start
    .space 156                  @ logo, empty: a console's own BIOS won't boot this image
    .ascii "PRESS ANY"          @ title, 12 bytes
    .space 3
    .ascii "ZPAE"               @ game code
    .ascii "ZZ"                 @ maker code
    .byte 0x96, 0, 0
    .space 7
    .byte 0                     @ version
    .byte 0                     @ checksum
    .space 2
    .ifdef GPIO
    .space 32                   @ a cartridge's sensor registers appear in the first of these
    .endif
    .ifdef EMERALD_HACK
    .org 0x108
    .asciz "pokemon emerald version"    @ where emulators look for an edited Pokémon Emerald
    .balign 4
    .endif

start:
    ldr sp, =0x03007f00
    ldr r0, =__data_load
    ldr r1, =__data_start
    ldr r2, =__data_end
1:  cmp r1, r2
    ldrlo r3, [r0], #4
    strlo r3, [r1], #4
    blo 1b
    ldr r1, =__bss_start
    ldr r2, =__bss_end
    mov r3, #0
2:  cmp r1, r2
    strlo r3, [r1], #4
    blo 2b
    ldr r0, =main
    bx r0
    .pool
