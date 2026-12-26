; MIT License, see LICENSE.
; Trades 16-byte blocks between two Game Boy Colors through the infrared port. A sends a block and
; the other console answers with its own. The whole screen is blue until a block arrives, green after
; a good one and red after a bad or missing one. The report is at $DE00.
DEF rP1 EQU $FF00
DEF rLCDC EQU $FF40
DEF rLY EQU $FF44
DEF rRP EQU $FF56
DEF rBCPS EQU $FF68
DEF rBCPD EQU $FF69

; Read enable, with the light off and on. Bit 1 reads 0 while the sensor sees light.
DEF RP_OFF EQU $C0
DEF RP_ON EQU $C1

DEF BLOCK_SIZE EQU 16

SECTION "Report", WRAM0[$DE00]
wGood: dw       ; blocks received whole
wBad: dw        ; blocks received broken, and answers that never came
wPad: db        ; the D-pad the other console held, 1 right, 2 left, 4 up, 8 down
wLight: db      ; 1 while the sensor sees light
wMix: dw        ; a mix of every byte of every good block

SECTION "Variables", WRAM0[$DE10]
wHeld: db       ; this console's buttons, D-pad in the low half and A in bit 4
wSent: db       ; blocks sent, which changes what each one holds
wOut: ds BLOCK_SIZE
wIn: ds BLOCK_SIZE

SECTION "Header", ROM0[$100]
    nop
    jp Start
    ds $150 - @, 0

; Waits \1 M-cycles, from 4 up in steps of 4.
MACRO wait
    ld a, (\1) / 4 - 1
    :dec a
    jr nz, :-
ENDM

SECTION "Main", ROM0
Start:
    di
    ld sp, $DFFF
.waitVBlank
    ldh a, [rLY]
    cp 144
    jr nz, .waitVBlank
    xor a
    ldh [rLCDC], a
    ld hl, $8000
    ld bc, $2000
.clearVRAM
    xor a
    ld [hli], a
    dec bc
    ld a, b
    or c
    jr nz, .clearVRAM
    ld hl, wGood
    ld b, 64
    xor a
.clearReport
    ld [hli], a
    dec b
    jr nz, .clearReport
    ld de, $7E0F
    call SetColor
    ld a, RP_OFF
    ldh [rRP], a
    ld a, $91
    ldh [rLCDC], a

; Watches the sensor all the time and the buttons once a frame.
Main:
.watch
    ldh a, [rRP]
    cpl
    rra
    and 1
    ld [wLight], a
    jr nz, .answer
    ldh a, [rLY]
    cp 144
    jr nz, .watch
    call ReadButtons
    ld a, [wHeld]
    ld b, a
    ld a, c
    ld [wHeld], a
    ld a, b
    cpl
    and c
    bit 4, a
    jr nz, .start
.leaveLine
    ldh a, [rLY]
    cp 144
    jr z, .leaveLine
    jr .watch

.answer
    call Receive
    jr c, .badAnswer
    call Good
    ; The other console has to turn from sending to listening.
    ld b, 20
    call Pause
    call Send
    jr .settle
.badAnswer
    call Bad
    jr .settle

.start
    call Send
    ; About a tenth of a second for the answer to start.
    ld de, 6000
.listen
    ldh a, [rRP]
    bit 1, a
    jr z, .answered
    dec de
    ld a, d
    or e
    jr nz, .listen
    call Bad
    jr .settle
.answered
    call Receive
    jr c, .badReply
    call Good
    jr .settle
.badReply
    call Bad
.settle
    ld b, 60
    call Pause
    jr Main

; C = the buttons held, D-pad in the low half and A in bit 4.
ReadButtons:
    ld a, $20
    ldh [rP1], a
    REPT 6
        ldh a, [rP1]
    ENDR
    cpl
    and $0F
    ld c, a
    ld a, $10
    ldh [rP1], a
    REPT 6
        ldh a, [rP1]
    ENDR
    cpl
    and 1
    swap a
    or c
    ld c, a
    ld a, $30
    ldh [rP1], a
    ret

; Waits B quarters of a thousand M-cycles.
Pause:
    wait 248
    dec b
    jr nz, Pause
    ret

; A long flash wakes the other console, then each bit is a short flash and a gap, short for 0 and
; long for 1. One more flash ends the last gap.
Send:
    call FillBlock
    ld a, RP_ON
    ldh [rRP], a
    ld b, 6
    call Pause
    ld a, RP_OFF
    ldh [rRP], a
    ld b, 8
    call Pause
    ld hl, wOut
    ld c, BLOCK_SIZE
.byte
    ld a, [hli]
    ld d, a
    ld b, 8
.bit
    call Flash
    wait 40
    sla d
    jr nc, .short
    wait 120
.short
    dec b
    jr nz, .bit
    dec c
    jr nz, .byte
Flash:
    ld a, RP_ON
    ldh [rRP], a
    wait 32
    ld a, RP_OFF
    ldh [rRP], a
    ret

; This console's D-pad, how many blocks it has sent, twelve bytes that follow from that, and two
; that check the rest.
FillBlock:
    ld hl, wOut
    ld a, [wHeld]
    and $0F
    ld [hli], a
    ld d, a         ; the sum
    ld a, [wSent]
    inc a
    ld [wSent], a
    ld [hli], a
    ld e, a         ; the exclusive or
    add d
    ld d, a
    ld a, [wOut]
    xor e
    ld e, a
    ld b, BLOCK_SIZE - 4
    ld a, [wSent]
.fill
    rlca
    add $9D
    ld [hli], a
    ld c, a
    add d
    ld d, a
    ld a, c
    xor e
    ld e, a
    ld a, c
    dec b
    jr nz, .fill
    ld a, d
    ld [hli], a
    ld [hl], e
    ret

; Reads a block whose first long flash has begun. Carry is set when it's broken.
Receive:
    call WaitForDark
    ret c
    call WaitForLight
    ret c
    ld hl, wIn
    ld c, BLOCK_SIZE
.byte
    ld b, 8
.bit
    call WaitForDark
    ret c
    call WaitForLight
    ret c
    ; E counted the gap, about 7 for a 0 and 20 for a 1.
    ld a, 12
    cp e            ; carry when the gap was long
    rl d
    dec b
    jr nz, .bit
    ld a, d
    ld [hli], a
    dec c
    jr nz, .byte
    call WaitForDark
    ret c

    ld hl, wIn
    ld de, 0
    ld b, BLOCK_SIZE - 2
.check
    ld a, [hli]
    ld c, a
    add d
    ld d, a
    ld a, c
    xor e
    ld e, a
    dec b
    jr nz, .check
    ld a, [hli]
    cp d
    jr nz, .broken
    ld a, [hl]
    cp e
    jr nz, .broken
    and a
    ret
.broken
    scf
    ret

; Both count in E and set carry when nothing changes for about 3 milliseconds.
WaitForDark:
    ld e, 0
.loop
    inc e
    jr z, TimedOut
    ldh a, [rRP]
    bit 1, a
    jr z, .loop
    and a
    ret

WaitForLight:
    ld e, 0
.loop
    inc e
    jr z, TimedOut
    ldh a, [rRP]
    bit 1, a
    jr nz, .loop
    and a
    ret

TimedOut:
    scf
    ret

Good:
    ld hl, wIn
    ld a, [hl]
    ld [wPad], a
    ld b, BLOCK_SIZE
    ld a, [wMix]
    ld e, a
    ld a, [wMix + 1]
    ld d, a
.mix
    ld a, [hli]
    xor e
    ld e, d
    rlca
    add d
    ld d, a
    dec b
    jr nz, .mix
    ld a, e
    ld [wMix], a
    ld a, d
    ld [wMix + 1], a
    ld hl, wGood
    ld de, $03E0
    jr Count

Bad:
    ld hl, wBad
    ld de, $001F
Count:
    inc [hl]
    jr nz, SetColor
    inc hl
    inc [hl]

; Waits for VBlank, then sets the screen to the color in DE.
SetColor:
    ldh a, [rLCDC]
    add a
    jr nc, .set
.waitVBlank
    ldh a, [rLY]
    cp 144
    jr nz, .waitVBlank
.set
    ld a, $80
    ldh [rBCPS], a
    ld a, e
    ldh [rBCPD], a
    ld a, d
    ldh [rBCPD], a
    ret
