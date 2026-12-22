/* Press Any test ROM: trades the D-pad over the link cable with another console running it.
 * Start makes this console drive the clock, and B and Start use a Game Boy Color's fast clock.
 * MIT License, see LICENSE. Built with GBDK-2020. */
#include <gb/gb.h>
#include <gb/cgb.h>
#include <gbdk/console.h>
#include <stdint.h>
#include <stdio.h>

#define LINES_BETWEEN_TRANSFERS 24
#define NOBODY 0x80 /* Never set in a byte a console sends, and always set in one from an empty port */

/* What a test reads. The stack is above it. */
typedef struct {
    uint16_t transfers;
    uint16_t errors;   /* Bytes whose count of earlier transfers was wrong */
    uint8_t received;  /* The last byte: the D-pad, then three bits of that count */
    uint8_t drives_clock;
    uint8_t fast;
    uint8_t history;   /* Mixes in every byte received */
} report_t;
#define REPORT ((volatile report_t *)0xDE00)

static uint8_t pad;

static uint8_t outgoing(void)
{
    return (pad & 0x0F) | ((uint8_t)(REPORT->transfers & 7) << 4);
}

static void show_pad(uint8_t row, uint8_t directions)
{
    static const char letters[] = "RLUD";
    uint8_t i;
    gotoxy(8, row);
    for (i = 0; i < 4; i++) putchar(directions & (1 << i) ? letters[i] : '-');
}

static void receive(uint8_t byte)
{
    if (byte & NOBODY) return;
    if ((byte >> 4) != (uint8_t)(REPORT->transfers & 7)) REPORT->errors++;
    if ((byte ^ REPORT->received) & 0x0F) show_pad(8, byte);
    REPORT->received = byte;
    REPORT->history = (uint8_t)(REPORT->history << 1 | REPORT->history >> 7) ^ byte;
    REPORT->transfers++;
}

static void wait_lines(uint8_t lines)
{
    uint8_t line = LY_REG;
    while (lines) {
        if (LY_REG != line) {
            line = LY_REG;
            lines--;
        }
    }
}

void main(void)
{
    uint8_t control = SIOF_XFER_START, previous = 0, i;
    for (i = 0; i < sizeof(report_t); i++) ((uint8_t *)REPORT)[i] = 0;
    gotoxy(5, 2);
    printf("LINK CABLE");
    gotoxy(1, 5);
    printf("HERE");
    gotoxy(1, 8);
    printf("THERE");
    show_pad(5, 0);
    show_pad(8, 0);
    SHOW_BKG;
    DISPLAY_ON;

    for (;;) {
        SB_REG = outgoing();
        SC_REG = control;
        while (SC_REG & SIOF_XFER_START) {
            pad = joypad();
            if (!REPORT->drives_clock && (pad & J_START)) {
                REPORT->drives_clock = 1;
                REPORT->fast = _cpu == CGB_TYPE && (pad & J_B);
                control = SIOF_XFER_START | SIOF_CLOCK_INT | (REPORT->fast ? SIOF_SPEED_32X : 0);
                gotoxy(1, 12);
                printf(REPORT->fast ? "FAST CLOCK" : "CLOCK");
                break;
            }
        }
        if (SC_REG & SIOF_XFER_START) {
            SC_REG = 0;
            continue;
        }
        receive(SB_REG);
        pad = joypad();
        if ((pad ^ previous) & 0x0F) show_pad(5, pad);
        previous = pad;
        if (REPORT->drives_clock) wait_lines(LINES_BETWEEN_TRANSFERS);
    }
}
