// Shows what a cartridge's sensors read and runs its motor. An emulator picks a cartridge's extra
// hardware by its game code, so one source makes three images: KYGE has a tilt sensor, RZWE a turn
// sensor and a motor, and U3IE a light sensor. A runs the motor and B runs it for part of each frame.
#include "../gba-common/screen.h"

#define WAITCNT REG16(0x04000204)
#define GAME_CODE (*(const volatile char *)0x080000ac)
#define TILT ((volatile u8 *)0x0e008000)
#define GPIO_DATA REG16(0x080000c4)
#define GPIO_DIRECTION REG16(0x080000c6)
#define GPIO_CONTROL REG16(0x080000c8)
// The latest readings, where a test can find them.
#define READINGS ((volatile u16 *)0x02000000)

enum { TILT_CENTER = 0x3a0, TURN_CENTER = 0x700, MOTOR = 8 };

static void draw_number(int x, int y, u32 value)
{
    char string[5] = "0000";
    static const u16 powers[4] = {1000, 100, 10, 1};
    for (int i = 0; i < 4; i++)
        while (value >= powers[i]) { value -= powers[i]; string[i]++; }
    fill(x, y, 48, 15, NAVY);
    text(x, y, 3, string, YELLOW);
}

static void read_tilt(void)
{
    if (!(TILT[0x300] & 0x80)) return;
    READINGS[0] = (TILT[0x300] & 0xf) << 8 | TILT[0x200];
    READINGS[1] = (TILT[0x500] & 0xf) << 8 | TILT[0x400];
}

static void start_tilt(void)
{
    TILT[0x000] = 0x55;
    TILT[0x100] = 0xaa;
}

// Four empty bits, then twelve of the reading. Bit 0 starts a reading, bit 1 is its clock and bit 2
// its data.
static void read_turn(void)
{
    u16 pins = GPIO_DATA & MOTOR;
    GPIO_DATA = pins | 3;
    GPIO_DATA = pins | 2;
    u32 value = 0;
    for (int i = 0; i < 16; i++) {
        value = value << 1 | (GPIO_DATA >> 2 & 1);
        GPIO_DATA = pins;
        GPIO_DATA = pins | 2;
    }
    READINGS[2] = value & 0xfff;
}

// Bit 1 takes a reading. Each pulse of bit 0 then counts up, and bit 3 rises once the count reaches
// it, so more light takes fewer.
static void read_light(void)
{
    GPIO_DATA = 2;
    GPIO_DATA = 0;
    u32 count = 0;
    while (count < 0xff && !(GPIO_DATA & 8)) {
        GPIO_DATA = 1;
        GPIO_DATA = 0;
        count++;
    }
    READINGS[3] = count;
}

static int clamp(int value, int low, int high)
{
    return value < low ? low : value > high ? high : value;
}

int main(void)
{
    int tilts = GAME_CODE == 'K', sees = GAME_CODE == 'U';
    DISPCNT = 0x0403; // Bitmap mode 3
    // The tilt sensor needs the slowest save timing and the cartridge clock. The rest speeds up ROM.
    WAITCNT = 0x4b17;
    fill(0, 0, WIDTH, HEIGHT, NAVY);
    text(sees ? 48 : 56, 7, 3, tilts ? "TILT SENSOR" : sees ? "LIGHT SENSOR" : "TURN SENSOR", WHITE);
    READINGS[0] = READINGS[1] = TILT_CENTER;
    READINGS[2] = TURN_CENTER;
    if (tilts) {
        start_tilt();
    } else {
        GPIO_CONTROL = 1;
        GPIO_DIRECTION = sees ? 7 : 11;
        if (!sees) text(8, 142, 2, "A RUMBLE  B HALF RUMBLE", WHITE);
    }

    int x = 112, y = 82;
    for (;;) {
        while (VCOUNT == HEIGHT) {}
        while (VCOUNT != HEIGHT) {}
        u16 held = ~KEYINPUT & 0x3ff;
        if (!tilts && !sees) GPIO_DATA = held & (A | B) ? MOTOR : 0;
        fill(x, y, 16, 16, NAVY);
        if (tilts) {
            read_tilt();
            start_tilt();
            // Both readings fall as the right and bottom edges go down, and the square rolls there.
            x = clamp(112 - (READINGS[0] - TILT_CENTER) / 4, 0, WIDTH - 16);
            y = clamp(82 - (READINGS[1] - TILT_CENTER) / 4, 42, HEIGHT - 16);
            draw_number(60, 24, READINGS[0]);
            draw_number(132, 24, READINGS[1]);
        } else if (sees) {
            read_light();
            // The reading falls in more light, and the square moves right.
            x = clamp(224 - READINGS[3], 0, WIDTH - 16);
            draw_number(96, 24, READINGS[3]);
        } else {
            read_turn();
            // The reading rises as the console turns clockwise.
            x = clamp(112 + (READINGS[2] - TURN_CENTER) / 4, 0, WIDTH - 16);
            draw_number(96, 24, READINGS[2]);
        }
        fill(x, y, 16, 16, RED);
        if (!tilts && !sees && (held & (A | B)) == B) {
            while (VCOUNT != 46) {} // Half a frame after the motor started
            GPIO_DATA = 0;
        }
    }
}
