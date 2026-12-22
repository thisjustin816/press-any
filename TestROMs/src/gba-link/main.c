// Trades buttons over the link cable with up to three more consoles running the same image. The first
// console starts eight transfers a frame in multiplayer mode. Each one carries every console's held
// buttons and a count of the transfers it has seen, so a lost, repeated or late one shows as an error.
// Select and Start together switch the port in and out of multiplayer mode for as long as they are held.
#include "../gba-common/screen.h"

#define SIOMULTI(index) REG16(0x04000120 + (index) * 2)
#define SIOCNT REG16(0x04000128)
#define SIOMLT_SEND REG16(0x0400012a)
#define RCNT REG16(0x04000134)
#define IF REG16(0x04000202)

// Multiplayer mode at 115,200 baud, with its interrupt on.
enum { MULTIPLAYER = 0x6003, CHILD = 4, READY = 8, BUSY = 0x80, SERIAL_INTERRUPT = 0x80 };
enum { PLAYERS = 4, TRANSFERS_PER_FRAME = 8, NOBODY = 0xffff };

// What a test reads, at the start of work RAM.
struct report {
    u32 transfers;
    u32 errors;
    u32 checksum;               // Of every word received, the same on every linked console
    u16 words[PLAYERS];         // The last transfer's, 0xffff from a console that isn't there
    u16 player;
    u16 ready;
};
#define REPORT ((volatile struct report *)0x02000000)

static void send(u16 held)
{
    SIOMLT_SEND = held | (REPORT->transfers & 31) << 10;
}

static void receive(void)
{
    u32 count = REPORT->transfers, checksum = REPORT->checksum;
    for (int i = 0; i < PLAYERS; i++) {
        u16 word = SIOMULTI(i);
        REPORT->words[i] = word;
        checksum = (checksum << 5 | checksum >> 27) ^ word;
        if (word != NOBODY && word >> 10 != (count & 31)) REPORT->errors++;
    }
    REPORT->checksum = checksum;
    REPORT->transfers = count + 1;
}

// Draws one part of a player's row, and leaves the rest for later calls so the cable never waits long
// for the picture. Part 0 is the name, parts 1 to 10 the buttons.
enum { PARTS = 11 };
static void draw_part(int player, int part, int linked, int lit)
{
    static const char labels[] = "ABESRLUDRL";
    int y = 34 + player * 30;
    if (part == 0) {
        char name[3] = {'P', '1' + player, 0};
        text(10, y + 2, 3, name, lit ? YELLOW : WHITE);
        return;
    }
    char label[2] = {labels[part - 1], 0};
    int x = 30 + part * 18;
    fill(x, y, 16, 18, !linked ? NAVY : lit ? GREEN : GRAY);
    text(x + 4, y + 2, 3, label, linked ? WHITE : GRAY);
}

int main(void)
{
    DISPCNT = 0x0403; // Bitmap mode 3
    fill(0, 0, WIDTH, HEIGHT, NAVY);
    text(66, 7, 3, "LINK CABLE", WHITE);
    for (u32 i = 0; i < sizeof(struct report) / 4; i++) ((volatile u32 *)REPORT)[i] = 0;
    for (int i = 0; i < PLAYERS; i++) REPORT->words[i] = NOBODY;

    RCNT = 0;
    SIOCNT = MULTIPLAYER;
    u16 held = 0;
    u8 drawn[PLAYERS][PARTS];
    for (int i = 0; i < PLAYERS * PARTS; i++) drawn[0][i] = 0xff;
    int line = 0, started = 0, player = 0, part = 0;
    send(held);

    for (;;) {
        int now = VCOUNT;
        if (now < line) started = 0;
        line = now;
        // The interrupt's flag rises when a transfer ends, whether or not interrupts are on.
        if (IF & SERIAL_INTERRUPT) {
            IF = SERIAL_INTERRUPT;
            receive();
            held = ~KEYINPUT & 0x3ff;
            send(held);
        }
        // A burst of mode changes, more than an emulator is likely to queue for the other console.
        if ((~KEYINPUT & 0x3ff) == (SELECT | START)) {
            for (int i = 0; i < 32; i++) RCNT = i & 1 ? 0 : 0x8000;
            // A transfer the burst cut short never ends, so the port starts over.
            SIOCNT = 0;
            SIOCNT = MULTIPLAYER;
            send(held);
        }
        u16 control = SIOCNT;
        REPORT->ready = !!(control & READY);
        REPORT->player = control >> 4 & 3;
        if (!(control & (CHILD | BUSY)) && control & READY && started < TRANSFERS_PER_FRAME && line >= started * 28) {
            started++;
            SIOCNT = MULTIPLAYER | BUSY;
        }

        u16 word = REPORT->words[player];
        int linked = word != NOBODY;
        int lit = part == 0 ? REPORT->player == player : linked && word >> (part - 1) & 1;
        if (drawn[player][part] != (linked << 1 | lit)) {
            drawn[player][part] = linked << 1 | lit;
            draw_part(player, part, linked, lit);
        }
        if (++part == PARTS) {
            part = 0;
            if (++player == PLAYERS) player = 0;
        }
    }
}
