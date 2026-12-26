// The few calls the page needs, over the app's SameBoyBridge. One game runs at a time.
#include "SameBoyBridge.h"
#include "boot_roms.h"

#include <emscripten.h>
#include <stdlib.h>
#include <string.h>

#define WIDTH 160
#define HEIGHT 144
#define PIXELS (WIDTH * HEIGHT)
// More than the longest frame's sound at 48 kHz, LCD-off frames included.
#define AUDIO_FRAMES 8192
#define CLOCK_TRAILER 48

static SBInstance *game;
static uint32_t shown[PIXELS];
static uint32_t previous[PIXELS];
static bool has_previous;
static bool blends_frames;
static SBStereoSample audio[AUDIO_FRAMES];
static size_t audio_count;
static uint8_t *battery;
static size_t battery_size;
static bool has_clock;

// Automatic's rules in the app's CartridgeHints, by header alone.
static SBModel model_for(const uint8_t *rom)
{
    if (rom[0x143] & 0x80) return SB_MODEL_CGB;
    if (rom[0x146] == 0x03 && rom[0x14b] == 0x33) return SB_MODEL_SGB2;
    bool nintendo = rom[0x14b] == 0x01 || (rom[0x14b] == 0x33 && rom[0x144] == '0' && rom[0x145] == '1');
    return nintendo ? SB_MODEL_CGB : SB_MODEL_MGB;
}

EMSCRIPTEN_KEEPALIVE bool web_load(const uint8_t *rom, size_t size, int color_correction, int palette, bool blend)
{
    if (size < 0x150) return false;
    if (game) SBDestroy(game);
    SBModel model = model_for(rom);
    game = SBCreate(model);
    if (!game) return false;

    bool booted;
    switch (model) {
        case SB_MODEL_CGB: booted = SBLoadBootROM(game, cgb_boot_fast, sizeof(cgb_boot_fast)); break;
        case SB_MODEL_SGB2: booted = SBLoadBootROM(game, sgb2_boot, sizeof(sgb2_boot)); break;
        default: booted = SBLoadBootROM(game, mgb_boot, sizeof(mgb_boot)); break;
    }
    if (!booted || !SBLoadROM(game, rom, size)) {
        SBDestroy(game);
        game = NULL;
        return false;
    }
    SBSetColorCorrection(game, (SBColorCorrection)color_correction);
    SBSetDMGPalette(game, (SBDMGPalette)palette);
    SBSetJoypadBouncing(game, false);
    blends_frames = blend;
    has_previous = false;
    has_clock = rom[0x147] == 0x0f || rom[0x147] == 0x10;
    battery_size = SBBatterySize(game);
    battery = realloc(battery, battery_size ? battery_size : 1);
    SBSaveBattery(game, battery, battery_size);
    return true;
}

// Loads a battery save, then runs the boot ROM out of sight. A save goes in first, since a game
// may read it with its first instructions.
EMSCRIPTEN_KEEPALIVE void web_start(const uint8_t *save, size_t size)
{
    if (size) SBLoadBattery(game, save, size);
    SBSaveBattery(game, battery, battery_size);
    SBSkipBootROM(game, NULL, 0);
}

EMSCRIPTEN_KEEPALIVE void web_input(unsigned buttons)
{
    SBSetInput(game, (SBInputState){
        .up = buttons & 1, .down = buttons & 2, .left = buttons & 4, .right = buttons & 8,
        .a = buttons & 16, .b = buttons & 32, .start = buttons & 64, .select = buttons & 128,
    });
}

// Runs one frame and returns its length in milliseconds.
EMSCRIPTEN_KEEPALIVE double web_run_frame(void)
{
    SBFrameView frame = SBRunFrame(game);
    for (size_t i = 0; i < PIXELS; i++) {
        uint32_t argb = frame.pixels[i];
        // Canvas pixels are RGBA bytes.
        uint32_t color = 0xff000000u | (argb & 0xff00) | ((argb >> 16) & 0xff) | ((argb & 0xff) << 16);
        uint32_t before = has_previous ? previous[i] : color;
        shown[i] = blends_frames ? 0xff000000u | ((color & before) + (((color ^ before) & 0xfefefe) >> 1)) : color;
        previous[i] = color;
    }
    has_previous = true;
    audio_count = SBDrainAudio(game, audio, AUDIO_FRAMES);
    return frame.emulated_nanoseconds / 1e6;
}

EMSCRIPTEN_KEEPALIVE const uint32_t *web_pixels(void) { return shown; }
EMSCRIPTEN_KEEPALIVE const SBStereoSample *web_audio(void) { return audio; }
EMSCRIPTEN_KEEPALIVE size_t web_audio_count(void) { return audio_count; }
EMSCRIPTEN_KEEPALIVE double web_rumble(void) { return SBConsumeRumbleAmplitude(game); }
EMSCRIPTEN_KEEPALIVE const uint8_t *web_battery(void) { return battery; }
EMSCRIPTEN_KEEPALIVE size_t web_battery_size(void) { return battery_size; }

// Copies the battery save out and says whether its RAM changed since the last copy. An MBC3 clock
// after the RAM moves by itself, so it doesn't count.
EMSCRIPTEN_KEEPALIVE bool web_read_battery(void)
{
    static uint8_t *old;
    if (!battery_size) return false;
    old = realloc(old, battery_size);
    memcpy(old, battery, battery_size);
    SBSaveBattery(game, battery, battery_size);
    size_t ram = has_clock ? battery_size - CLOCK_TRAILER : battery_size;
    return memcmp(old, battery, ram) != 0;
}
