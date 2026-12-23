; MIT License, see LICENSE.
; Reads $FF64 before and after knocking there, as docs/app-detection.md describes, and shows both:
; 16 bytes in hexadecimal each time, then the name in the answer, or NO ANSWER. The bytes are also
; at $DE00 and $DE10. A Game Boy Color runs it in color. After the answer it gives the controller colors.
DEF rLCDC EQU $FF40
DEF rLY EQU $FF44
DEF rBGP EQU $FF47
DEF rBCPS EQU $FF68
DEF rBCPD EQU $FF69
DEF rKNOCK EQU $FF64

DEF NAME_SIZE EQU 9

SECTION "Report", WRAM0[$DE00]
wBefore: ds 16
wAfter: ds 16

SECTION "Header", ROM0[$100]
    nop
    jp Start
    ds $150 - @, 0

SECTION "Main", ROM0
Start:
    di
    ld sp, $DFFF
    ld hl, wBefore
    call ReadAnswer
    call Knock
    ld hl, wAfter
    call ReadAnswer

.waitVBlank
    ldh a, [rLY]
    cp 144
    jr nz, .waitVBlank
    xor a
    ldh [rLCDC], a
    ld hl, $8000
    ld de, Font
    ld bc, FontEnd - Font
    call Copy
    ld hl, $9800
    ld bc, $400
.clearMap
    xor a
    ld [hli], a
    dec bc
    ld a, b
    or c
    jr nz, .clearMap
    ld a, $E4
    ldh [rBGP], a
    ld a, $80
    ldh [rBCPS], a
    ld hl, Colors
    ld b, 8
.color
    ld a, [hli]
    ldh [rBCPD], a
    dec b
    jr nz, .color

    ld hl, $9800 + 1 * 32 + 1
    ld de, BeforeText
    call DrawText
    ld hl, $9800 + 3 * 32 + 1
    ld de, wBefore
    call DrawBytes
    ld hl, $9800 + 7 * 32 + 1
    ld de, AfterText
    call DrawText
    ld hl, $9800 + 9 * 32 + 1
    ld de, wAfter
    call DrawBytes

    ld hl, $9800 + 13 * 32 + 1
    call IsPressAny
    ld de, NoAnswerText
    jr nz, .result
    call GiveColors
    ld de, Name
.result
    call DrawText
    ld a, $91
    ldh [rLCDC], a
.forever
    jr .forever

Knock:
    ld de, KnockBytes
    ld b, KnockBytes.end - KnockBytes
    jr SendBytes

GiveColors:
    ld de, ColorBytes
    ld b, ColorBytes.end - ColorBytes

; Writes the B bytes at DE to the address. Keeps HL.
SendBytes:
    ld a, [de]
    inc de
    ldh [rKNOCK], a
    dec b
    jr nz, SendBytes
    ret

; Reads 16 bytes to HL.
ReadAnswer:
    ld b, 16
.byte
    ldh a, [rKNOCK]
    ld [hli], a
    dec b
    jr nz, .byte
    ret

; Returns Z when the answer starts with the name. Keeps HL.
IsPressAny:
    push hl
    ld hl, wAfter
    ld de, Name
    ld b, NAME_SIZE
.byte
    ld a, [de]
    cp [hl]
    jr nz, .done
    inc de
    inc hl
    dec b
    jr nz, .byte
.done
    pop hl
    ret

; Copies BC bytes from DE to HL.
Copy:
    ld a, [de]
    ld [hli], a
    inc de
    dec bc
    ld a, b
    or c
    jr nz, Copy
    ret

; Writes the zero-terminated ASCII string at DE to the map at HL as font tiles.
DrawText:
    ld a, [de]
    and a
    ret z
    sub 32
    ld [hli], a
    inc de
    jr DrawText

; Writes the 16 bytes at DE in hexadecimal to the map at HL, eight to a row.
DrawBytes:
    call .row
    ld bc, 32 - 16
    add hl, bc
.row
    ld b, 8
.byte
    ld a, [de]
    swap a
    call .digit
    ld a, [de]
    call .digit
    inc de
    dec b
    jr nz, .byte
    ret
.digit
    and $0F
    add '0' - 32
    cp '9' - 32 + 1
    jr c, .draw
    add 'A' - '9' - 1
.draw
    ld [hli], a
    ret

KnockBytes: db "KNOCK"
.end
; Green for A and B, and indigo for the D-pad, START and SELECT.
ColorBytes: db "COLOR", 46, 160, 120, 70, 60, 130
.end
BeforeText: db "BEFORE THE KNOCK", 0
AfterText: db "AFTER THE KNOCK", 0
NoAnswerText: db "NO ANSWER", 0
Name: db "PRESS ANY", 0

; White, light gray, dark gray and black.
Colors: dw $7FFF, $56B5, $294A, 0

INCLUDE "font.inc"
