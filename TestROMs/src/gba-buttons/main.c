// Shows which of the ten buttons are held, a moving square and a save counter, in the console's
// 240x160 bitmap mode. L plays a tone on the left, R a higher one on the right, and A a sampled
// one on both, so a test can tell the shoulder buttons and the two sound paths apart.
typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;

#define REG16(address) (*(volatile u16 *)(address))
#define REG32(address) (*(volatile u32 *)(address))
#define DISPCNT REG16(0x04000000)
#define VCOUNT REG16(0x04000006)
#define KEYINPUT REG16(0x04000130)
#define VRAM ((volatile u16 *)0x06000000)
#define SRAM ((volatile u8 *)0x0e000000)

enum { WIDTH = 240, HEIGHT = 160 };
enum { WHITE = 0x7fff, NAVY = 0x3063, GRAY = 0x318c, GREEN = 0x1ee4, RED = 0x14bf, YELLOW = 0x2b7f };
enum { A = 1, B = 2, SELECT = 4, START = 8, RIGHT = 16, LEFT = 32, UP = 64, DOWN = 128, R = 256, L = 512 };

// Emulators and flash carts look for this text to pick the kind of save memory.
__attribute__((used)) static const char save_type[] __attribute__((aligned(4))) = "SRAM_V113";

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

struct button { u16 mask; u8 x, y, width; const char *label; };
static const struct button buttons[] = {
    {L, 8, 6, 28, "L"}, {R, 204, 6, 28, "R"},
    {UP, 32, 58, 20, "U"}, {LEFT, 8, 80, 20, "L"}, {RIGHT, 56, 80, 20, "R"}, {DOWN, 32, 102, 20, "D"},
    {B, 172, 86, 20, "B"}, {A, 204, 72, 20, "A"},
    {SELECT, 88, 110, 28, "SE"}, {START, 124, 110, 28, "ST"},
};

static void draw_button(const struct button *button, int held)
{
    fill(button->x, button->y, button->width, 18, held ? GREEN : GRAY);
    int length = button->label[1] ? 21 : 9;
    text(button->x + (button->width - length) / 2 + 1, button->y + 2, 3, button->label, WHITE);
}

static void draw_counter(u32 count)
{
    char string[5] = "0000";
    static const u16 powers[4] = {1000, 100, 10, 1};
    for (int i = 0; i < 4; i++)
        while (count >= powers[i]) { count -= powers[i]; string[i]++; }
    fill(130, 40, 48, 15, NAVY);
    text(130, 40, 3, string, YELLOW);
}

// Save memory has an 8-bit bus, so it takes a byte at a time.
static u32 read_counter(void)
{
    if (SRAM[0] != 'P' || SRAM[1] != 'A') return 0;
    return SRAM[2] | SRAM[3] << 8;
}

static void write_counter(u32 count)
{
    SRAM[0] = 'P';
    SRAM[1] = 'A';
    SRAM[2] = count & 0xff;
    SRAM[3] = count >> 8;
}

static u32 count_up(u32 count)
{
    count = count >= 9999 ? 0 : count + 1;
    write_counter(count);
    draw_counter(count);
    return count;
}

// A 512 Hz triangle at 16,384 samples a second: 32 samples a cycle.
enum { SAMPLES = 8192, SAMPLE_FRAMES = 29 };
static signed char samples[SAMPLES] __attribute__((aligned(4)));

static void start_sample(void)
{
    REG32(0x040000c4) = 0; // Sound DMA off
    REG16(0x04000102) = 0; // Timer 0 off
    REG16(0x04000082) = REG16(0x04000082) | 0x0b04; // Sample sound A at full volume on both sides, buffer cleared
    REG32(0x040000bc) = (u32)samples;
    REG32(0x040000c0) = 0x040000a0;
    REG32(0x040000c4) = 0xb6400000; // Four words each time the buffer runs low
    REG16(0x04000100) = 65536 - 1024;
    REG16(0x04000102) = 0x80;
}

static void stop_sample(void)
{
    REG32(0x040000c4) = 0;
    REG16(0x04000102) = 0;
    REG16(0x04000082) = 0x0802; // Buffer cleared, sample sound on neither side
}

int main(void)
{
    DISPCNT = 0x0403; // Bitmap mode 3
    fill(0, 0, WIDTH, HEIGHT, NAVY);
    text(56, 7, 3, "GBA BUTTONS", WHITE);
    text(62, 40, 3, "SAVE", WHITE);

    for (int i = 0; i < SAMPLES; i++) {
        int phase = i & 31;
        samples[i] = (phase < 16 ? phase * 8 : 256 - phase * 8) - 64;
    }
    REG16(0x04000084) = 0x80;   // Sound on
    REG16(0x04000080) = 0x1277; // Square 1 left, square 2 right, full volume
    stop_sample();

    u32 count = count_up(read_counter());
    u16 previous = 0;
    int x = 8, step = 2, sample_frame = 0;
    for (int i = 0; i < 10; i++) draw_button(&buttons[i], 0);

    for (;;) {
        while (VCOUNT == HEIGHT) {}
        while (VCOUNT != HEIGHT) {}
        u16 held = ~KEYINPUT & 0x3ff;
        u16 changed = held ^ previous;
        previous = held;

        fill(x, 136, 16, 16, NAVY);
        x += step;
        if (x <= 8 || x >= WIDTH - 24) step = -step;
        fill(x, 136, 16, 16, RED);

        for (int i = 0; i < 10; i++)
            if (changed & buttons[i].mask) draw_button(&buttons[i], held & buttons[i].mask);
        if (changed & held & A) count = count_up(count);

        if (changed & L) {
            REG16(0x04000062) = held & L ? 0xf080 : 0;
            REG16(0x04000064) = 0x8000 | (2048 - 298); // 440 Hz
        }
        if (changed & R) {
            REG16(0x04000068) = held & R ? 0xf080 : 0;
            REG16(0x0400006c) = 0x8000 | (2048 - 149); // 880 Hz
        }
        if (changed & A) {
            sample_frame = 0;
            if (!(held & A)) stop_sample();
        }
        if (held & A) {
            if (sample_frame == 0) start_sample();
            if (++sample_frame == SAMPLE_FRAMES) sample_frame = 0;
        }
    }
}
