// Keeps two numbers in the two halves of a 128 KB flash save and shows the cartridge clock. Emulators
// turn both on for an edited Pokémon Emerald, which they know by the text start.s puts at 0x108. It
// holds nothing else of that game. The first number counts boots and the second A presses.
#include "../gba-common/screen.h"

#define FLASH ((volatile u8 *)0x0e000000)
#define GPIO_DATA REG16(0x080000c4)
#define GPIO_DIRECTION REG16(0x080000c6)
#define GPIO_CONTROL REG16(0x080000c8)
// The latest date and time, as the clock's seven BCD bytes from the year to the second.
#define CLOCK ((volatile u8 *)0x02000000)

enum { CLOCK_LINE = 1, DATA_LINE = 2, SELECT_LINE = 4 };
// Read as the clock takes them, lowest bit first.
enum { WRITE_CONTROL = 0x46, READ_DATE_TIME = 0xa6, HOURS_24 = 0x40 };

static void flash_command(u8 command)
{
    FLASH[0x5555] = 0xaa;
    FLASH[0x2aaa] = 0x55;
    FLASH[0x5555] = command;
}

static void flash_wait(u8 value)
{
    while (FLASH[0] != value) {}
}

static u8 load(int bank)
{
    flash_command(0xb0);
    FLASH[0] = bank;
    return FLASH[0] == 0xff ? 0 : FLASH[0];
}

static void save(int bank, u8 value)
{
    flash_command(0xb0);
    FLASH[0] = bank;
    flash_command(0x80);
    FLASH[0x5555] = 0xaa;
    FLASH[0x2aaa] = 0x55;
    FLASH[0] = 0x30; // Erases the first 4 KB
    flash_wait(0xff);
    flash_command(0xa0);
    FLASH[0] = value;
    flash_wait(value);
}

static void clock_start(void)
{
    GPIO_DATA = CLOCK_LINE;
    GPIO_DIRECTION = CLOCK_LINE | DATA_LINE | SELECT_LINE;
    GPIO_DATA = CLOCK_LINE | SELECT_LINE;
}

static void clock_send(u8 byte)
{
    for (int i = 0; i < 8; i++, byte >>= 1) {
        u16 pins = SELECT_LINE | (byte & 1 ? DATA_LINE : 0);
        GPIO_DATA = pins;
        GPIO_DATA = pins;
        GPIO_DATA = pins | CLOCK_LINE;
    }
}

static u8 clock_receive(void)
{
    u8 byte = 0;
    for (int i = 0; i < 8; i++) {
        GPIO_DATA = SELECT_LINE;
        GPIO_DATA = SELECT_LINE;
        GPIO_DATA = SELECT_LINE | CLOCK_LINE;
        byte |= (GPIO_DATA & DATA_LINE ? 1 : 0) << i;
    }
    return byte;
}

static void clock_read(void)
{
    clock_start();
    clock_send(READ_DATE_TIME);
    GPIO_DIRECTION = CLOCK_LINE | SELECT_LINE;
    for (int i = 0; i < 7; i++) CLOCK[i] = clock_receive();
    GPIO_DATA = CLOCK_LINE;
}

static void draw_digits(int x, int y, u8 tens, u8 ones, u16 color)
{
    char string[3] = {'0' + tens, '0' + ones, 0};
    fill(x, y, 32, 20, NAVY);
    text(x, y, 4, string, color);
}

static void draw_number(int y, u8 value)
{
    u8 tens = 0;
    while (value >= 100) value -= 100;
    while (value >= 10) { value -= 10; tens++; }
    draw_digits(152, y, tens, value, YELLOW);
}

int main(void)
{
    DISPCNT = 0x0403; // Bitmap mode 3
    fill(0, 0, WIDTH, HEIGHT, NAVY);
    text(28, 7, 3, "CLOCK AND SAVE", WHITE);
    text(56, 100, 4, "BOOTS", WHITE);
    text(56, 130, 4, "A", WHITE);

    GPIO_CONTROL = 1;
    clock_start();
    clock_send(WRITE_CONTROL);
    clock_send(HOURS_24);
    GPIO_DATA = CLOCK_LINE;

    u8 presses = load(1), boots = load(0) + 1;
    save(0, boots);
    draw_number(100, boots);
    draw_number(130, presses);

    static const u8 columns[3] = {56, 104, 152};
    u16 last = 0;
    for (;;) {
        while (VCOUNT == HEIGHT) {}
        while (VCOUNT != HEIGHT) {}
        u16 held = ~KEYINPUT & 0x3ff;
        if (held & ~last & A) {
            save(1, ++presses);
            draw_number(130, presses);
        }
        last = held;
        clock_read();
        // Year, month and day above hour, minute and second. The day of the week is between them.
        for (int i = 0; i < 3; i++) {
            draw_digits(columns[i], 34, CLOCK[i] >> 4, CLOCK[i] & 15, WHITE);
            draw_digits(columns[i], 64, CLOCK[i + 4] >> 4, CLOCK[i + 4] & 15, GREEN);
        }
    }
}
