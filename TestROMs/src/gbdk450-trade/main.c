/* Press Any test ROM: trades blocks of data over the link cable with another console running it, and
 * then its D-pad once a frame, the way a trading game does. A on either console starts, and that one
 * drives the clock.
 * MIT License, see LICENSE. Built with GBDK-2020. */
#include <gb/gb.h>
#include <gbdk/console.h>
#include <stdint.h>
#include <stdio.h>

#define PREAMBLE_SIZE 6
#define DATA_SIZE 424
/* A checksum, and a little more since the consoles can be a byte or two apart. */
#define BLOCK_SIZE (PREAMBLE_SIZE + DATA_SIZE + 2 + 4)
#define PADS 120

/* What a console without the clock waits with, and what the other one sends to take the clock. */
#define FOLLOWER 0x02
#define DRIVER 0x01
/* Bytes that are never part of a block's data. */
#define PREAMBLE 0xFD
#define NOTHING 0xFE
/* Marks a D-pad, with a two-bit count above the directions. */
#define PAD 0x40

/* What a test reads. The stack is above it. */
typedef struct {
    uint16_t rounds;
    uint16_t errors;       /* Blocks and D-pads that came through wrong */
    uint16_t history;      /* Mixes in every block received */
    uint16_t block_frames; /* How long the latest block took */
    uint8_t received_pad;
    uint8_t role;
    uint8_t longest_wait;  /* The most frames one byte took */
} report_t;
#define REPORT ((volatile report_t *)0xDD00)

static volatile uint8_t role, received, outgoing, is_new;
static uint8_t block[BLOCK_SIZE], others[BLOCK_SIZE];

static void on_serial(void)
{
    received = SB_REG;
    if (role) {
        SB_REG = outgoing;
    } else if (received == DRIVER) {
        role = FOLLOWER;
        SB_REG = 0;
    } else if (received == FOLLOWER) {
        role = DRIVER;
        SB_REG = 0;
    }
    outgoing = NOTHING;
    is_new = 1;
    if (role != DRIVER) SC_REG = SIOF_XFER_START;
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

static uint8_t trade_byte(uint8_t byte)
{
    uint8_t start = (uint8_t)sys_time;
    is_new = 0;
    outgoing = byte;
    if (role == DRIVER) SC_REG = SIOF_XFER_START | SIOF_CLOCK_INT;
    while (!is_new) {}
    start = (uint8_t)sys_time - start;
    if (start > REPORT->longest_wait) REPORT->longest_wait = start;
    /* Time for the other console to get its next byte ready. */
    if (role == DRIVER) wait_lines(4);
    return received;
}

static uint16_t sum(const uint8_t *data, uint16_t count)
{
    uint16_t total = 1;
    while (count--) total = (uint16_t)(total << 1 | total >> 15) ^ *data++;
    return total;
}

/* What a console sends depends on everything it has received, so one wrong byte shows in every
 * round after it. */
static void fill_block(void)
{
    uint16_t value = REPORT->history ^ REPORT->rounds ^ ((uint16_t)role << 8), i;
    for (i = 0; i < PREAMBLE_SIZE; i++) block[i] = PREAMBLE;
    for (; i < PREAMBLE_SIZE + DATA_SIZE; i++) {
        value = value * 109 + 1021;
        block[i] = (uint8_t)(value >> 8) & 0x7F;
    }
    value = sum(block + PREAMBLE_SIZE, DATA_SIZE);
    block[i++] = (uint8_t)value & 0x7F;
    block[i++] = (uint8_t)(value >> 8) & 0x7F;
    while (i < BLOCK_SIZE) block[i++] = 0;
}

static void trade_block(void)
{
    uint16_t i, start = sys_time, value;
    uint8_t first = 0;
    while (trade_byte(PREAMBLE) != PREAMBLE) {}
    for (i = 0; i < BLOCK_SIZE; i++) others[i] = trade_byte(block[i]);
    REPORT->block_frames = sys_time - start;

    while (first < PREAMBLE_SIZE + 2 && others[first] == PREAMBLE) first++;
    value = sum(others + first, DATA_SIZE);
    if (others[first + DATA_SIZE] != ((uint8_t)value & 0x7F)
        || others[first + DATA_SIZE + 1] != ((uint8_t)(value >> 8) & 0x7F)) REPORT->errors++;
    REPORT->history = (REPORT->history << 1 | REPORT->history >> 15) ^ value;
}

static void trade_pads(void)
{
    uint8_t count = 0, sent = 0, byte, last = 0;
    while (count < PADS) {
        if (role == DRIVER) wait_vbl_done();
        byte = trade_byte(PAD | (sent++ & 3) << 4 | (joypad() & 0x0F));
        if (byte == PREAMBLE) break;
        if (!(byte & PAD) || byte == NOTHING) continue;
        if (last && ((byte - last) & 0x30) != 0x10) REPORT->errors++;
        last = byte & 0x70;
        REPORT->received_pad = byte & 0x0F;
        count++;
    }
}

static void show(void)
{
    gotoxy(1, 8);
    printf("ROUNDS %u  ", REPORT->rounds);
    gotoxy(1, 10);
    printf("ERRORS %u  ", REPORT->errors);
    gotoxy(1, 12);
    printf("FRAMES %u  ", REPORT->block_frames);
}

void main(void)
{
    uint8_t i;
    for (i = 0; i < sizeof(report_t); i++) ((uint8_t *)REPORT)[i] = 0;
    gotoxy(4, 2);
    printf("BLOCK TRADES");
    gotoxy(1, 5);
    printf("PRESS A");
    SHOW_BKG;
    DISPLAY_ON;

    CRITICAL {
        add_SIO(on_serial);
    }
    set_interrupts(VBL_IFLAG | SIO_IFLAG);
    outgoing = NOTHING;
    SB_REG = FOLLOWER;
    SC_REG = SIOF_XFER_START;
    while (!role) {
        wait_vbl_done();
        if (joypad() & J_A) {
            SB_REG = DRIVER;
            SC_REG = SIOF_XFER_START | SIOF_CLOCK_INT;
            for (i = 0; i < 10 && !role; i++) wait_vbl_done();
            if (role) break;
            SB_REG = FOLLOWER;
            SC_REG = SIOF_XFER_START;
        }
    }
    REPORT->role = role;
    gotoxy(1, 5);
    printf(role == DRIVER ? "CLOCK    " : "NO CLOCK ");

    for (;;) {
        fill_block();
        trade_block();
        REPORT->rounds++;
        show();
        trade_pads();
    }
}
