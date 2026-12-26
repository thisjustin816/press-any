// Registers, buttons, colors and lettering for the console's 240x160 bitmap mode.
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;

#define REG16(address) (*(volatile u16 *)(address))
#define REG32(address) (*(volatile u32 *)(address))
#define DISPCNT REG16(0x04000000)
#define VCOUNT REG16(0x04000006)
#define KEYINPUT REG16(0x04000130)
#define VRAM ((volatile u16 *)0x06000000)

enum { WIDTH = 240, HEIGHT = 160 };
enum { WHITE = 0x7fff, NAVY = 0x3063, GRAY = 0x318c, GREEN = 0x1ee4, RED = 0x14bf, YELLOW = 0x2b7f };
enum { A = 1, B = 2, SELECT = 4, START = 8, RIGHT = 16, LEFT = 32, UP = 64, DOWN = 128, R = 256, L = 512 };

// Three by five pixel letters, one octal digit per row from the top.
static const u16 letters[26] = {
    025755, 065656, 034443, 065556, 074647, 074644, 034553, 055755, 072227, 011152, 055655, 044447, 057755,
    065555, 025552, 065644, 025563, 065655, 034216, 072222, 055557, 055552, 055775, 055255, 055222, 071247,
};
static const u16 digits[10] = {
    075557, 026227, 071747, 071717, 055711, 074717, 074757, 071111, 075757, 075717,
};

static void fill(int x, int y, int width, int height, u16 color)
{
    for (int row = y; row < y + height; row++)
        for (int column = x; column < x + width; column++) VRAM[row * WIDTH + column] = color;
}

static void text(int x, int y, int scale, const char *string, u16 color)
{
    for (; *string; string++, x += 4 * scale) {
        u16 shape = 0;
        if (*string >= 'A' && *string <= 'Z') shape = letters[*string - 'A'];
        else if (*string >= '0' && *string <= '9') shape = digits[*string - '0'];
        for (int row = 0; row < 5; row++)
            for (int column = 0; column < 3; column++)
                if (shape >> (14 - row * 3 - column) & 1)
                    fill(x + column * scale, y + row * scale, scale, scale, color);
    }
}
