#include "SameBoyBridge.h"

// The pinned core keeps its three render-color tables in the unsaved struct section.
#ifndef GB_INTERNAL
#define GB_INTERNAL
#endif
#if __has_include(<sameboy/gb.h>)
#include <sameboy/gb.h>
#else
#include "gb.h"
#endif

#include "SBGameBoyPrinter.h"

#include <ctype.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define SB_WIDTH 160u
#define SB_HEIGHT 144u
#define SB_PICTURE_LEFT ((SB_BORDERED_WIDTH - SB_WIDTH) / 2u)
#define SB_PICTURE_TOP ((SB_BORDERED_HEIGHT - SB_HEIGHT) / 2u)
#define SB_AUDIO_CAPACITY 32768u
#define SB_SAMPLE_RATE 48000u
// Reading FF50 returns bit 0 set once the boot ROM has unmapped itself.
#define SB_IO_BOOT_ROM_DISABLE 0xff50u
// The serial port's registers, within the I/O page.
#define SB_IO_SB 0x01u
#define SB_IO_SC 0x02u
// Where a game knocks to learn what it is running on, as docs/app-detection.md describes. No console
// has a register here: writes do nothing and reads give 0xFF.
#define SB_IO_KNOCK 0xff64u
// SameBoy's boot ROMs hand off within a few seconds; 20 emulated seconds (in 8 MHz ticks) is a backstop.
#define SB_BOOT_SKIP_TICK_LIMIT (20ull * 8388608ull)
// Larger than any battery trailer SameBoy reads after the cartridge RAM (48 bytes at most).
#define SB_BATTERY_READ_PADDING 64u
// The most a GB/GBC cartridge maps (MBC5's 512 banks of 16 KB), and the largest image the app
// imports or a patch produces.
#define SB_MAX_ROM_SIZE (8u * 1024u * 1024u)
// Enough for the longest Blargg report, which the harness drains every frame.
#define SB_SERIAL_CAPACITY 4096u
// Every RGB555 color.
#define SB_CAMERA_PIXELS (128u * 112u)

typedef struct {
    uint8_t shot[SB_CAMERA_PIXELS];
    uint8_t sequence[SB_CAMERA_PIXELS * 3];
    uint8_t next_channel;
} SBCameraCapture;

typedef struct {
    uint8_t luminance[SB_PRINTER_MAX_PIXELS];
    uint8_t height, top_margin, bottom_margin, exposure;
    bool follows_copy;
} SBPrinterBuffer;

static const uint8_t sb_knock[] = {'K', 'N', 'O', 'C', 'K'};
// Followed by SB_CONTROLLER_COLORS_SIZE bytes of color.
static const uint8_t sb_color[] = {'C', 'O', 'L', 'O', 'R'};

typedef struct {
    // The bytes of the color message heard so far.
    size_t progress;
    uint8_t bytes[SB_CONTROLLER_COLORS_SIZE];
} SBColorExchange;

struct SBInstance {
    GB_gameboy_t *gb;
    uint32_t *pixels;
    // While the border is drawn, the core renders the whole television picture here and each frame's
    // middle is copied into `pixels`.
    uint32_t *bordered_pixels;
    // The television picture with its middle recolored, while colors are remapped.
    uint32_t *bordered_display_pixels;
    bool wants_border, draws_border, has_captured_border;
    GB_sgb_border_t captured_border;
    SBStereoSample audio[SB_AUDIO_CAPACITY];
    _Atomic size_t audio_read;
    _Atomic size_t audio_write;
    _Atomic uint64_t rumble_bits;
    bool vblank;
    bool has_run; // Whether any emulation has run since the image was loaded or reset.
    bool previewing;
    SBDMGPalette dmg_palette;
    // The background, OBJ0 and OBJ1 shades of the boot and custom palettes, light to dark.
    uint16_t boot_palette[SB_PALETTE_COLORS];
    uint32_t custom_palette[SB_PALETTE_COLORS];
    SBColorCorrection correction;
    bool gbc_colors_on_agb;
    // While remapping, the core renders uncorrected colors into `pixels` and each frame is colored
    // into `display_pixels` through `color_table`: every RGB555 color as `color_table_model`'s
    // screen shows it with `color_table_correction`.
    bool remaps_colors;
    uint32_t *display_pixels;
    uint32_t *color_table;
    GB_model_t color_table_model;
    SBColorCorrection color_table_correction;
    uint8_t serial[SB_SERIAL_CAPACITY];
    size_t serial_count;
    uint8_t serial_byte;
    uint8_t serial_bits;
    uint8_t camera_frame[SB_CAMERA_PIXELS * 3];
    SBCameraCapture camera;
    bool camera_pending;
    bool printer_connected;
    bool printer_overflow;
    SBGameBoyPrinter printer;
    SBPrinterBuffer printer_readout;
    SBPrinterBuffer printer_queue[16];
    size_t printer_count;
    SBPrinterEvent printer_events[64];
    size_t printer_event_count;
    // Every tick the core has run; sb_printer_time turns it into the printer's time.
    uint64_t ticks;
    struct SBCable *cable;
    struct SBRemoteCable *remote;
    uint8_t knock_answer[SB_KNOCK_ANSWER_MAX];
    size_t knock_answer_size;
    // The bytes of the knock heard so far, then of the answer given.
    size_t knock_progress;
    SBColorExchange color;
    uint8_t controller_colors[SB_CONTROLLER_COLORS_SIZE];
    bool has_controller_colors;
};

// The cable to a console on another device.
struct SBRemoteCable {
    // One of these is empty.
    SBRemotePort port;
    SBRemoteLightPort light;
    struct SBRemoteLine {
        // The console's ticks since the cable went in.
        uint64_t ticks;
        // What is left of the other console's byte, and how many bits of it.
        uint8_t incoming, bits;
        // The console has started a bit and not finished it.
        bool is_shifting;
        // This console's light, and how many times the other one's has changed.
        bool is_lit;
        uint64_t light_changes;
    } line;
};

struct SBSnapshot {
    struct SBRemoteLine line;
    uint64_t ticks;
    size_t knock_progress;
    SBColorExchange color;
    size_t size;
    uint8_t console[];
};

// A frame, in the core's 8 MHz ticks.
#define SB_TICKS_PER_FRAME 140448

// The cable between two consoles.
struct SBCable {
    SBInstance *consoles[SB_LINKED_CONSOLES];
    // The bit each console is shifting out.
    bool bits[SB_LINKED_CONSOLES];
    // How far the first console is ahead, in ticks times the other's clock rate, since a Super Game
    // Boy runs faster than the others.
    int64_t lead;
    // The second console's latest finished picture. It runs on into the next one.
    uint32_t picture[SB_WIDTH * SB_HEIGHT];
    uint32_t bordered_picture[SB_BORDERED_WIDTH * SB_BORDERED_HEIGHT];
    bool has_bordered_picture;
};

// A finished copy, its pixels already through the print's palette: 0 white to 3 black.
static void sb_printer_print(void *context, const uint8_t *pixels, uint8_t height,
                             uint8_t top, uint8_t bottom, uint8_t exposure, bool follows_copy)
{
    SBInstance *instance = context;
    if (!instance || instance->previewing || !height || height > 200) return;
    if (instance->printer_count == 16) {
        instance->printer_overflow = true;
        return;
    }
    SBPrinterBuffer *output = &instance->printer_queue[instance->printer_count++];
    output->height = height;
    output->top_margin = top;
    output->bottom_margin = bottom;
    output->exposure = exposure;
    output->follows_copy = follows_copy;
    for (size_t i = 0; i < 160u * height; i++) output->luminance[i] = (uint8_t)(255u - pixels[i] * 85u);
}

// Keeps the newest events; the oldest goes when the log is full.
static void sb_printer_event(void *context, const SBPEvent *event)
{
    SBInstance *instance = context;
    if (!instance || instance->previewing) return;
    if (instance->printer_event_count == 64) {
        memmove(instance->printer_events, instance->printer_events + 1,
                63 * sizeof(instance->printer_events[0]));
        instance->printer_event_count--;
    }
    instance->printer_events[instance->printer_event_count++] = (SBPrinterEvent){
        (double)event->time / (double)SBP_TICKS_PER_SECOND, event->kind, event->command,
        event->compression, event->status, event->length, event->checksum_ok, event->ignored,
    };
}

// The printer keeps real time. The core counts twice its clock rate, which is faster on a Super
// Game Boy than SBP_TICKS_PER_SECOND assumes.
static uint64_t sb_printer_time(SBInstance *instance, uint64_t ticks)
{
    uint64_t rate = 2ull * GB_get_unmultiplied_clock_rate(instance->gb);
    if (rate == SBP_TICKS_PER_SECOND) return ticks;
    return ticks / rate * SBP_TICKS_PER_SECOND + ticks % rate * SBP_TICKS_PER_SECOND / rate;
}

static uint64_t sb_printer_now(SBInstance *instance)
{
    return sb_printer_time(instance, instance->ticks + instance->gb->cycles_since_run);
}

static void sb_printer_bit_start(GB_gameboy_t *gb, bool bit)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (instance) sbp_bit_from_game_boy(&instance->printer, sb_printer_now(instance), bit);
}

static bool sb_printer_bit_end(GB_gameboy_t *gb)
{
    SBInstance *instance = GB_get_user_data(gb);
    return instance ? sbp_bit_to_game_boy(&instance->printer) : true;
}

void SBSetJoypadBouncing(SBInstance *instance, bool enabled)
{
    if (!instance || !instance->gb) return;
    GB_set_emulate_joypad_bouncing(instance->gb, enabled);
}

void SBSetPrinterConnected(SBInstance *instance, bool connected)
{
    if (!instance || !instance->gb) return;
    instance->printer_connected = connected;
    // The port holds the cable, and the printer goes back in when that comes out.
    if (instance->cable) return;
    GB_disconnect_serial(instance->gb);
    instance->printer_count = 0;
    instance->printer_event_count = 0;
    instance->printer_overflow = false;
    sbp_reset(&instance->printer, sb_printer_print, instance);
    sbp_set_event_callback(&instance->printer, sb_printer_event);
    if (!connected) return;
    // The printer here follows the printer's firmware (SBGameBoyPrinter.c) rather than the
    // core's own, which has no timeouts or packet errors.
    GB_set_serial_transfer_bit_start_callback(instance->gb, sb_printer_bit_start);
    GB_set_serial_transfer_bit_end_callback(instance->gb, sb_printer_bit_end);
}

SBPrinterActivity SBGetPrinterActivity(SBInstance *instance)
{
    if (!instance || !instance->printer_connected) return SB_PRINTER_IDLE;
    if (sbp_is_printing(&instance->printer)) return SB_PRINTER_PRINTING;
    if (sbp_is_receiving(&instance->printer)) return SB_PRINTER_RECEIVING;
    return SB_PRINTER_IDLE;
}

bool SBPopPrinterOutput(SBInstance *instance, SBPrinterOutput *output)
{
    if (!instance || !output || !instance->printer_count) return false;
    instance->printer_readout = instance->printer_queue[0];
    SBPrinterBuffer *readout = &instance->printer_readout;
    *output = (SBPrinterOutput){readout->luminance, readout->height, readout->top_margin,
                                readout->bottom_margin, readout->exposure, readout->follows_copy};
    instance->printer_count--;
    memmove(instance->printer_queue, instance->printer_queue + 1,
            instance->printer_count * sizeof(instance->printer_queue[0]));
    return true;
}

bool SBPopPrinterEvent(SBInstance *instance, SBPrinterEvent *event)
{
    if (!instance || !event || !instance->printer_event_count) return false;
    *event = instance->printer_events[0];
    instance->printer_event_count--;
    memmove(instance->printer_events, instance->printer_events + 1,
            instance->printer_event_count * sizeof(instance->printer_events[0]));
    return true;
}

bool SBConsumePrinterOverflow(SBInstance *instance)
{
    if (!instance) return false;
    bool overflow = instance->printer_overflow;
    instance->printer_overflow = false;
    return overflow;
}

static uint8_t sb_camera_pixel(GB_gameboy_t *gb, uint8_t x, uint8_t y)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (!instance || x >= 128 || y >= 112) return 128;
    return instance->camera.shot[y * 128u + x];
}

static void sb_camera_requested(GB_gameboy_t *gb)
{
    SBInstance *instance = GB_get_user_data(gb);
    size_t ram_size = 0;
    uint8_t *ram = GB_get_direct_access(gb, GB_DIRECT_ACCESS_CART_RAM, &ram_size, NULL);
    uint8_t *request = ram && ram_size >= 0x100 ? ram + 0xf0 : NULL;
    bool valid = request && !memcmp(request, "RGB?", 4) && request[4] == 1 && request[5] <= 3;
    // A new request clears the entire reply and reserved area. A leftover HOST reply cannot
    // select a channel for a legacy exposure or reuse an earlier sequence.
    for (unsigned i = 6; valid && i < 16; i++) valid = request[i] == 0;
    uint8_t channel = valid ? request[5] : 0;
    const uint8_t *source = instance->camera_frame;
    if (channel) {
        if (channel == 1 || channel != instance->camera.next_channel) {
            memcpy(instance->camera.sequence, instance->camera_frame, sizeof(instance->camera.sequence));
        }
        source = instance->camera.sequence;
        instance->camera.next_channel = channel == 3 ? 0 : channel + 1;
    } else {
        instance->camera.next_channel = 0;
    }
    for (size_t i = 0; i < SB_CAMERA_PIXELS; i++) {
        const uint8_t *rgb = source + i * 3;
        instance->camera.shot[i] = channel ? rgb[channel - 1]
            : (77u * rgb[0] + 150u * rgb[1] + 29u * rgb[2] + 128u) >> 8;
    }
    if (valid) memcpy(request + 6, "HOST\x01\x00", 6);
    instance->camera_pending = true;
}

static unsigned sb_run(SBInstance *instance)
{
    unsigned ticks = GB_run(instance->gb);
    instance->ticks += ticks;
    if (instance->remote) instance->remote->line.ticks += ticks;
    // SameBoy sets the busy bit after calling the request callback, so completion must wait
    // until that CPU step returns. The shot stays fixed while the cartridge reads its tiles.
    if (instance->camera_pending) {
        instance->camera_pending = false;
        GB_camera_updated(instance->gb);
    }
    return ticks;
}

bool SBHasCamera(SBInstance *instance)
{
    return instance && instance->gb && instance->gb->cartridge_type->mbc_type == GB_CAMERA;
}

bool SBHasAccelerometer(SBInstance *instance)
{
    return instance && instance->gb && GB_has_accelerometer(instance->gb);
}

void SBSetAccelerometer(SBInstance *instance, double x, double y)
{
    if (!instance || !instance->gb) return;
    GB_set_accelerometer_values(instance->gb, x, y);
}

bool SBSetCameraFrame(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!instance) return false;
    if (!bytes && size == 0) {
        memset(instance->camera_frame, 128, sizeof(instance->camera_frame));
        memset(instance->camera.shot, 128, sizeof(instance->camera.shot));
        memset(instance->camera.sequence, 128, sizeof(instance->camera.sequence));
        instance->camera.next_channel = 0;
        return true;
    }
    if (!bytes || size != SB_CAMERA_PIXELS) return false;
    for (size_t i = 0; i < SB_CAMERA_PIXELS; i++) {
        memset(instance->camera_frame + i * 3, bytes[i], 3);
    }
    return true;
}

bool SBSetCameraRGBFrame(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!bytes && size == 0) return SBSetCameraFrame(instance, NULL, 0);
    if (!instance || !bytes || size != sizeof(instance->camera_frame)) return false;
    memcpy(instance->camera_frame, bytes, size);
    return true;
}

static const uint32_t *sb_color_table(SBInstance *instance, GB_model_t model);

static uint32_t sb_boot_color(GB_gameboy_t *gb, const uint32_t *table, uint16_t color)
{
    return table ? table[color] : GB_convert_rgb15(gb, color, false);
}

static void sb_apply_dmg_palette(SBInstance *instance)
{
    GB_gameboy_t *gb = instance->gb;
    // A Super Game Boy colors the picture with the palettes the game sends it.
    if (GB_is_cgb(gb) || GB_is_sgb(gb)) return;

    const GB_palette_t *colors;
    switch (instance->dmg_palette) {
        case SB_DMG_PALETTE_DMG: colors = &GB_PALETTE_DMG; break;
        case SB_DMG_PALETTE_MGB: colors = &GB_PALETTE_MGB; break;
        case SB_DMG_PALETTE_GBL: colors = &GB_PALETTE_GBL; break;
        default: colors = &GB_PALETTE_GREY; break;
    }
    GB_set_palette(gb, colors);

    uint32_t encoded[SB_PALETTE_COLORS], lcd_off;
    if (instance->dmg_palette == SB_DMG_PALETTE_BOOT) {
        // A Game Boy Color's boot palettes are Game Boy Color colors, so Soft softens them as it does
        // on a Game Boy Color.
        const uint32_t *soft = instance->correction == SB_COLOR_CORRECTION_SOFT
            ? sb_color_table(instance, GB_MODEL_CGB_E) : NULL;
        for (unsigned i = 0; i < SB_PALETTE_COLORS; i++) {
            encoded[i] = sb_boot_color(gb, soft, instance->boot_palette[i]);
        }
        lcd_off = sb_boot_color(gb, soft, 0x7fff);
    }
    else if (instance->dmg_palette == SB_DMG_PALETTE_CUSTOM) {
        for (unsigned i = 0; i < SB_PALETTE_COLORS; i++) {
            encoded[i] = 0xff000000u | instance->custom_palette[i];
        }
        lcd_off = encoded[0];
    }
    else {
        return;
    }
    memcpy(gb->background_palettes_rgb, encoded, 4 * sizeof(encoded[0]));
    memcpy(gb->object_palettes_rgb, encoded + 4, 8 * sizeof(encoded[0]));
    gb->background_palettes_rgb[4] = lcd_off;
}

static uint32_t sb_encode_bgra(GB_gameboy_t *gb, uint8_t r, uint8_t g, uint8_t b)
{
    (void)gb;
    return 0xff000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | (uint32_t)b;
}

static GB_color_correction_mode_t sb_correction_mode(SBColorCorrection mode)
{
    switch (mode) {
        case SB_COLOR_CORRECTION_OFF: return GB_COLOR_CORRECTION_DISABLED;
        case SB_COLOR_CORRECTION_ACCURATE:
        case SB_COLOR_CORRECTION_SOFT: return GB_COLOR_CORRECTION_MODERN_ACCURATE;
        case SB_COLOR_CORRECTION_REDUCE_CONTRAST: return GB_COLOR_CORRECTION_REDUCE_CONTRAST;
        case SB_COLOR_CORRECTION_LOW_CONTRAST: return GB_COLOR_CORRECTION_LOW_CONTRAST;
        case SB_COLOR_CORRECTION_BOOST_CONTRAST: return GB_COLOR_CORRECTION_MODERN_BOOST_CONTRAST;
        case SB_COLOR_CORRECTION_BALANCED:
        default: return GB_COLOR_CORRECTION_MODERN_BALANCED;
    }
}

static double sb_srgb_to_linear(double c)
{
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
}

static uint8_t sb_linear_to_srgb(double c)
{
    c = c < 0 ? 0 : c > 1 ? 1 : c;
    double encoded = c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055;
    return (uint8_t)lround(encoded * 255);
}

// OKLab's matrices are Björn Ottosson's (https://bottosson.github.io/posts/oklab/).
uint32_t SBSoftenColor(uint32_t argb)
{
    double r = sb_srgb_to_linear(((argb >> 16) & 0xff) / 255.0);
    double g = sb_srgb_to_linear(((argb >> 8) & 0xff) / 255.0);
    double b = sb_srgb_to_linear((argb & 0xff) / 255.0);

    double l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    double m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    double s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    double lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
    double green_red = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    double blue_yellow = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;

    lightness = pow(fmax(lightness, 0), 0.92);
    green_red *= 0.80;
    blue_yellow *= 0.80;

    l = lightness + 0.3963377774 * green_red + 0.2158037573 * blue_yellow;
    m = lightness - 0.1055613458 * green_red - 0.0638541728 * blue_yellow;
    s = lightness - 0.0894841775 * green_red - 1.2914855480 * blue_yellow;
    l = l * l * l;
    m = m * m * m;
    s = s * s * s;
    return (argb & 0xff000000u)
        | (uint32_t)sb_linear_to_srgb(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s) << 16
        | (uint32_t)sb_linear_to_srgb(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s) << 8
        | (uint32_t)sb_linear_to_srgb(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
}

// Every RGB555 color as `model`'s screen shows it, worked out on a Game Boy that exists only for this.
static bool sb_fill_color_table(uint32_t *table, SBColorCorrection correction, GB_model_t model)
{
    GB_gameboy_t *allocation = GB_alloc();
    if (!allocation) return false;
    GB_gameboy_t *helper = GB_init(allocation, model);
    if (!helper) {
        GB_dealloc(allocation);
        return false;
    }
    GB_set_rgb_encode_callback(helper, sb_encode_bgra);
    GB_set_color_correction_mode(helper, sb_correction_mode(correction));
    bool soft = correction == SB_COLOR_CORRECTION_SOFT;
    for (uint32_t color = 0; color < SB_RGB555_COLORS; color++) {
        uint32_t converted = GB_convert_rgb15(helper, (uint16_t)color, false);
        table[color] = soft ? SBSoftenColor(converted) : converted;
    }
    GB_free(helper);
    GB_dealloc(helper);
    return true;
}

bool SBFillAdvanceColorTable(uint32_t *table, SBColorCorrection correction)
{
    return table && sb_fill_color_table(table, correction, GB_MODEL_AGB_A);
}

// The table for the instance's correction, kept until that or the model changes. NULL if memory
// runs out.
static const uint32_t *sb_color_table(SBInstance *instance, GB_model_t model)
{
    if (instance->color_table && instance->color_table_correction == instance->correction &&
        instance->color_table_model == model) {
        return instance->color_table;
    }
    if (!instance->color_table) {
        instance->color_table = malloc(SB_RGB555_COLORS * sizeof(uint32_t));
        if (!instance->color_table) return NULL;
    }
    if (!sb_fill_color_table(instance->color_table, instance->correction, model)) return NULL;
    instance->color_table_correction = instance->correction;
    instance->color_table_model = model;
    return instance->color_table;
}

// Two pictures are colored through a table. Game Boy Color colors on a Game Boy Advance, where
// only a corrected picture needs it, since Original is the same on both screens. And Soft on a
// Game Boy Color, Advance or Player, which the core can't show itself. A Super Game Boy plays Soft
// as Modern Accurate, and a Game Boy's palette is never corrected.
static void sb_apply_correction(SBInstance *instance)
{
    GB_gameboy_t *gb = instance->gb;
    bool agb = gb->model == GB_MODEL_AGB_A || gb->model == GB_MODEL_GBP_A;
    bool gbc_screen = agb && instance->gbc_colors_on_agb && instance->correction != SB_COLOR_CORRECTION_OFF;
    bool soft = GB_is_cgb(gb) && instance->correction == SB_COLOR_CORRECTION_SOFT;
    bool remap = gbc_screen || soft;
    if (remap && !instance->display_pixels) {
        instance->display_pixels = calloc(SB_WIDTH * SB_HEIGHT, sizeof(uint32_t));
    }
    instance->remaps_colors = remap && instance->display_pixels &&
        sb_color_table(instance, gbc_screen ? GB_MODEL_CGB_E : gb->model);
    GB_set_color_correction_mode(gb, instance->remaps_colors ? GB_COLOR_CORRECTION_DISABLED
                                                             : sb_correction_mode(instance->correction));
    sb_apply_dmg_palette(instance);
}

static void sb_audio_callback(GB_gameboy_t *gb, GB_sample_t *sample)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (!instance || !sample || instance->previewing) return;

    size_t write = atomic_load_explicit(&instance->audio_write, memory_order_relaxed);
    size_t next = (write + 1u) % SB_AUDIO_CAPACITY;
    size_t read = atomic_load_explicit(&instance->audio_read, memory_order_acquire);
    if (next == read) return;

    instance->audio[write] = (SBStereoSample){.left = sample->left, .right = sample->right};
    atomic_store_explicit(&instance->audio_write, next, memory_order_release);
}

static void sb_rumble_callback(GB_gameboy_t *gb, double amplitude)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (!instance || instance->previewing) return;

    uint64_t bits = 0;
    memcpy(&bits, &amplitude, sizeof(bits));
    atomic_store_explicit(&instance->rumble_bits, bits, memory_order_release);
}

static void sb_vblank_callback(GB_gameboy_t *gb, GB_vblank_type_t type)
{
    (void)type;
    SBInstance *instance = GB_get_user_data(gb);
    if (instance) instance->vblank = true;
}

static uint8_t sb_knock_read(GB_gameboy_t *gb, uint16_t address, uint8_t data);

// The core calls back for every read while this is set, so it is only set during an exchange.
static void sb_set_knock_progress(SBInstance *instance, size_t progress)
{
    instance->knock_progress = progress;
    GB_set_read_memory_callback(instance->gb, progress ? sb_knock_read : NULL);
}

// Returns whether the byte belongs to a color message.
static bool sb_color_write(SBInstance *instance, uint8_t value)
{
    SBColorExchange *color = &instance->color;
    if (color->progress < sizeof(sb_color)) {
        if (value == sb_color[color->progress]) color->progress++;
        else color->progress = value == sb_color[0];
        return color->progress > 0;
    }
    size_t given = color->progress - sizeof(sb_color);
    color->bytes[given] = value;
    if (given + 1 < sizeof(color->bytes)) {
        color->progress++;
        return true;
    }
    memcpy(instance->controller_colors, color->bytes, sizeof(color->bytes));
    instance->has_controller_colors = true;
    color->progress = 0;
    return true;
}

static bool sb_knock_write(GB_gameboy_t *gb, uint16_t address, uint8_t value)
{
    if (address != SB_IO_KNOCK) return true;
    SBInstance *instance = GB_get_user_data(gb);
    size_t heard = instance->knock_progress;
    // The C in KNOCK doesn't start a color.
    bool is_knocking = heard > 0 && heard < sizeof(sb_knock) && value == sb_knock[heard];
    if (!is_knocking && sb_color_write(instance, value)) heard = 0;
    else if (heard < sizeof(sb_knock) && value == sb_knock[heard]) heard++;
    else heard = value == sb_knock[0];
    sb_set_knock_progress(instance, heard);
    return true;
}

static uint8_t sb_knock_read(GB_gameboy_t *gb, uint16_t address, uint8_t data)
{
    if (address != SB_IO_KNOCK) return data;
    SBInstance *instance = GB_get_user_data(gb);
    size_t progress = instance->knock_progress;
    if (progress < sizeof(sb_knock)) {
        sb_set_knock_progress(instance, 0);
        return data;
    }
    size_t given = progress - sizeof(sb_knock);
    sb_set_knock_progress(instance, given + 1 < instance->knock_answer_size ? progress + 1 : 0);
    return instance->knock_answer[given];
}

bool SBSetKnockAnswer(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!instance || !instance->gb || size > SB_KNOCK_ANSWER_MAX || (size > 0 && !bytes)) return false;
    if (size > 0) memcpy(instance->knock_answer, bytes, size);
    instance->knock_answer_size = size;
    sb_set_knock_progress(instance, 0);
    GB_set_write_memory_callback(instance->gb, size > 0 ? sb_knock_write : NULL);
    return true;
}

bool SBGetControllerColors(const SBInstance *instance, uint8_t colors[SB_CONTROLLER_COLORS_SIZE])
{
    if (!instance || !instance->has_controller_colors) return false;
    memcpy(colors, instance->controller_colors, SB_CONTROLLER_COLORS_SIZE);
    return true;
}

static uint64_t sb_ticks_to_nanoseconds(GB_gameboy_t *gb, uint64_t ticks)
{
    return ticks * 1000000000ull / 2u / GB_get_clock_rate(gb); /* / 2 because ticks are 8MHz units */
}

static GB_model_t sb_model(SBModel model)
{
    switch (model) {
        case SB_MODEL_CGB:
            return GB_MODEL_CGB_E;
        case SB_MODEL_MGB:
            return GB_MODEL_MGB;
        case SB_MODEL_SGB:
            return GB_MODEL_SGB_NTSC;
        case SB_MODEL_SGB2:
            return GB_MODEL_SGB2;
        case SB_MODEL_AGB:
            return GB_MODEL_AGB_A;
        case SB_MODEL_GBP:
            return GB_MODEL_GBP_A;
        case SB_MODEL_DMG:
        default:
            return GB_MODEL_DMG_B;
    }
}

SBInstance *SBCreate(SBModel model)
{
    SBInstance *instance = calloc(1, sizeof(*instance));
    if (!instance) return NULL;

    instance->pixels = calloc(SB_WIDTH * SB_HEIGHT, sizeof(uint32_t));
    if (!instance->pixels) {
        free(instance);
        return NULL;
    }

    GB_gameboy_t *allocation = GB_alloc();
    if (!allocation) {
        free(instance->pixels);
        free(instance);
        return NULL;
    }

    instance->gb = GB_init(allocation, sb_model(model));
    if (!instance->gb) {
        GB_dealloc(allocation);
        free(instance->pixels);
        free(instance);
        return NULL;
    }

    instance->correction = SB_COLOR_CORRECTION_BALANCED;
    atomic_init(&instance->audio_read, 0);
    atomic_init(&instance->audio_write, 0);
    atomic_init(&instance->rumble_bits, 0);

    // The pixel buffer holds 160x144. SameBoy's default draws a Super Game Boy's 256x224 border
    // around the picture, which wouldn't fit; sb_update_border switches buffers with the mode.
    GB_set_border_mode(instance->gb, GB_BORDER_NEVER);
    if (GB_get_screen_width(instance->gb) != SB_WIDTH || GB_get_screen_height(instance->gb) != SB_HEIGHT) {
        GB_free(instance->gb);
        GB_dealloc(instance->gb);
        free(instance->pixels);
        free(instance);
        return NULL;
    }
    GB_set_user_data(instance->gb, instance);
    SBSetCameraFrame(instance, NULL, 0);
    GB_set_camera_get_pixel_callback(instance->gb, sb_camera_pixel);
    GB_set_camera_update_request_callback(instance->gb, sb_camera_requested);
    GB_set_rgb_encode_callback(instance->gb, sb_encode_bgra);
    GB_set_pixels_output(instance->gb, instance->pixels);
    GB_set_sample_rate(instance->gb, SB_SAMPLE_RATE);
    // SameBoy starts with no high-pass filter, which lets a channel left on at volume 0 hold a
    // constant level at the output.
    GB_set_highpass_filter_mode(instance->gb, GB_HIGHPASS_ACCURATE);
    GB_apu_set_sample_callback(instance->gb, sb_audio_callback);
    GB_set_rumble_callback(instance->gb, sb_rumble_callback);
    // SameBoy starts with rumble disabled, which never calls the callback. Only cartridges that
    // have a motor rumble; the app routes it to a controller or the phone.
    GB_set_rumble_mode(instance->gb, GB_RUMBLE_CARTRIDGE_ONLY);
    GB_set_vblank_callback(instance->gb, sb_vblank_callback);
    // GameplayDriver paces frames itself, so the core must never sleep to keep real time. Turbo with
    // no cap and no frame skipping is that mode; a reset keeps it.
    GB_set_turbo_mode(instance->gb, true, true);
    GB_set_turbo_cap(instance->gb, 0);
    return instance;
}

void SBDestroy(SBInstance *instance)
{
    if (!instance) return;
    SBUnplugCable(instance);
    SBUnplugRemoteCable(instance);
    if (instance->gb) {
        GB_free(instance->gb);
        GB_dealloc(instance->gb);
    }
    free(instance->pixels);
    free(instance->display_pixels);
    free(instance->bordered_pixels);
    free(instance->bordered_display_pixels);
    free(instance->color_table);
    free(instance);
}

static void sb_copy_middle(uint32_t *bordered, uint32_t *picture, bool into_bordered)
{
    for (unsigned y = 0; y < SB_HEIGHT; y++) {
        uint32_t *middle = bordered + (SB_PICTURE_TOP + y) * SB_BORDERED_WIDTH + SB_PICTURE_LEFT;
        uint32_t *line = picture + y * SB_WIDTH;
        if (into_bordered) memcpy(middle, line, SB_WIDTH * sizeof(uint32_t));
        else memcpy(line, middle, SB_WIDTH * sizeof(uint32_t));
    }
}

// A Super Game Boy always has a border, its own until the game sends one. Other hardware has only
// the one captured for it, so without it the core keeps drawing the picture alone rather than
// SameBoy's own artwork.
static void sb_update_border(SBInstance *instance)
{
    GB_gameboy_t *gb = instance->gb;
    bool draws = instance->wants_border && (GB_is_sgb(gb) || instance->has_captured_border);
    if (draws && !instance->bordered_pixels) {
        instance->bordered_pixels = calloc(SB_BORDERED_WIDTH * SB_BORDERED_HEIGHT, sizeof(uint32_t));
        if (!instance->bordered_pixels) draws = false;
    }
    if (instance->has_captured_border) {
        memcpy(&gb->borrowed_border, &instance->captured_border, sizeof(gb->borrowed_border));
        gb->has_sgb_border = true;
        gb->tried_loading_sgb_border = true;
    }
    if (draws == instance->draws_border) return;
    // The core doesn't redraw while the LCD is off, so the picture moves over.
    if (draws) sb_copy_middle(instance->bordered_pixels, instance->pixels, true);
    else sb_copy_middle(instance->bordered_pixels, instance->pixels, false);
    instance->draws_border = draws;
    GB_set_border_mode(gb, draws ? GB_BORDER_ALWAYS : GB_BORDER_NEVER);
    GB_set_pixels_output(gb, draws ? instance->bordered_pixels : instance->pixels);
}

void SBSetBorderShown(SBInstance *instance, bool shown)
{
    if (!instance || !instance->gb) return;
    instance->wants_border = shown;
    sb_update_border(instance);
}

void SBSetCapturedBorder(SBInstance *instance, const uint8_t border[SB_BORDER_BYTES])
{
    if (!instance || !instance->gb || !border || GB_is_sgb(instance->gb)) return;
    memcpy(&instance->captured_border, border, sizeof(instance->captured_border));
    instance->has_captured_border = true;
    sb_update_border(instance);
}

_Static_assert(sizeof(GB_sgb_border_t) == SB_BORDER_BYTES, "SB_BORDER_BYTES is the size of the core's border");

static uint32_t sb_encode_nothing(GB_gameboy_t *gb, uint8_t r, uint8_t g, uint8_t b)
{
    (void)gb, (void)r, (void)g, (void)b;
    return 0;
}

bool SBCaptureBorder(const uint8_t *rom, size_t rom_size, const uint8_t *boot_rom, size_t boot_rom_size,
                     unsigned max_frames, uint8_t border[SB_BORDER_BYTES])
{
    if (!rom || rom_size < 0x150 || rom_size > SB_MAX_ROM_SIZE || !boot_rom || !boot_rom_size || !border) return false;
    GB_gameboy_t *allocation = GB_alloc();
    if (!allocation) return false;
    GB_gameboy_t *gb = GB_init(allocation, GB_MODEL_SGB2);
    uint32_t *pixels = gb ? calloc(SB_WIDTH * SB_HEIGHT, sizeof(uint32_t)) : NULL;
    if (!pixels) {
        if (gb) GB_free(gb);
        GB_dealloc(allocation);
        return false;
    }
    GB_set_border_mode(gb, GB_BORDER_NEVER);
    GB_set_rgb_encode_callback(gb, sb_encode_nothing);
    GB_set_pixels_output(gb, pixels);
    GB_set_turbo_mode(gb, true, true);
    GB_set_turbo_cap(gb, 0);
    GB_load_boot_rom_from_buffer(gb, boot_rom, boot_rom_size);
    GB_load_rom_from_buffer(gb, rom, rom_size);

    bool found = false;
    for (unsigned frame = 0; frame < max_frames && !found; frame++) {
        GB_run_frame(gb);
        // Counts down from the moment the game has sent a whole border.
        found = gb->sgb->border_animation != 0;
    }
    if (found) {
        GB_sgb_border_t sent = gb->sgb->pending_border;
        // The border's color 0 shows the game's.
        sent.palette[0] = gb->sgb->effective_palettes[0];
        memcpy(border, &sent, sizeof(sent));
    }
    GB_free(gb);
    GB_dealloc(gb);
    free(pixels);
    return found;
}

bool SBLoadBootROM(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!instance || !instance->gb || !bytes || size == 0) return false;
    GB_load_boot_rom_from_buffer(instance->gb, bytes, size);
    return true;
}

bool SBLoadROM(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!instance || !instance->gb || !bytes || size < 0x150 || size > SB_MAX_ROM_SIZE) return false;
    // SameBoy copies the image into an allocation rounded up to a power of two, at least 32 KB,
    // and writes to it without checking that the allocation succeeded. Make sure that much
    // memory is available first, so a failure is reported instead of crashing the core.
    size_t rounded = 0x8000;
    while (rounded < size) rounded <<= 1;
    void *probe = malloc(rounded);
    if (!probe) return false;
    free(probe);
    GB_load_rom_from_buffer(instance->gb, bytes, size);
    SBSetCameraFrame(instance, NULL, 0);
    instance->camera_pending = false;
    GB_reset(instance->gb);
    SBSetPrinterConnected(instance, instance->printer_connected);
    sb_apply_dmg_palette(instance);
    instance->has_run = false;
    // Loading an image drops the border the core had for the last one.
    instance->has_captured_border = false;
    sb_update_border(instance);
    return true;
}

bool SBSkipBootROM(SBInstance *instance, const uint8_t *fast_boot_rom, size_t fast_boot_rom_size)
{
    if (!instance || !instance->gb) return false;
    GB_gameboy_t *gb = instance->gb;

    // The boot ROM is only read as it executes, so swapping it before the first instruction is the
    // same as having loaded the fast variant to begin with.
    if (!instance->has_run && fast_boot_rom && fast_boot_rom_size > 0) {
        GB_load_boot_rom_from_buffer(gb, fast_boot_rom, fast_boot_rom_size);
    }
    instance->has_run = true;

    GB_set_rendering_disabled(gb, true);
    uint64_t ticks = 0;
    bool finished = GB_safe_read_memory(gb, SB_IO_BOOT_ROM_DISABLE) & 1;
    while (!finished && ticks < SB_BOOT_SKIP_TICK_LIMIT) {
        ticks += sb_run(instance);
        finished = GB_safe_read_memory(gb, SB_IO_BOOT_ROM_DISABLE) & 1;
    }
    GB_set_rendering_disabled(gb, false);

    // Drop the boot chime.
    size_t write = atomic_load_explicit(&instance->audio_write, memory_order_acquire);
    atomic_store_explicit(&instance->audio_read, write, memory_order_release);
    return finished;
}

void SBSetInput(SBInstance *instance, SBInputState input)
{
    if (!instance || !instance->gb) return;
    GB_set_key_state(instance->gb, GB_KEY_UP, input.up);
    GB_set_key_state(instance->gb, GB_KEY_DOWN, input.down);
    GB_set_key_state(instance->gb, GB_KEY_LEFT, input.left);
    GB_set_key_state(instance->gb, GB_KEY_RIGHT, input.right);
    GB_set_key_state(instance->gb, GB_KEY_A, input.a);
    GB_set_key_state(instance->gb, GB_KEY_B, input.b);
    GB_set_key_state(instance->gb, GB_KEY_START, input.start);
    GB_set_key_state(instance->gb, GB_KEY_SELECT, input.select);
}

// The latest picture as it is shown.
static const uint32_t *sb_shown_pixels(SBInstance *instance)
{
    if (instance->draws_border) sb_copy_middle(instance->bordered_pixels, instance->pixels, false);
    if (!instance->remaps_colors) return instance->pixels;
    // Uncorrected channels are a 5-bit value repeated into 8 bits, so the top 5 bits are the
    // value. The core's buffer is left as drawn, since it isn't redrawn while the LCD is off.
    for (size_t i = 0; i < SB_WIDTH * SB_HEIGHT; i++) {
        uint32_t pixel = instance->pixels[i];
        uint32_t color = ((pixel >> 19) & 0x1f) | (((pixel >> 11) & 0x1f) << 5) | (((pixel >> 3) & 0x1f) << 10);
        instance->display_pixels[i] = instance->color_table[color];
    }
    return instance->display_pixels;
}

// The latest picture with its border, or NULL while there is none. Call sb_shown_pixels first.
static const uint32_t *sb_shown_bordered_pixels(SBInstance *instance)
{
    if (!instance->draws_border || !instance->remaps_colors) {
        return instance->draws_border ? instance->bordered_pixels : NULL;
    }
    size_t size = SB_BORDERED_WIDTH * SB_BORDERED_HEIGHT * sizeof(uint32_t);
    if (!instance->bordered_display_pixels) instance->bordered_display_pixels = malloc(size);
    if (!instance->bordered_display_pixels) return NULL;
    memcpy(instance->bordered_display_pixels, instance->bordered_pixels, size);
    sb_copy_middle(instance->bordered_display_pixels, instance->display_pixels, true);
    return instance->bordered_display_pixels;
}

static SBFrameView sb_frame(SBInstance *instance, const uint32_t *pixels, const uint32_t *bordered, uint64_t ticks)
{
    return (SBFrameView){
        .bordered_pixels = bordered,
        .width = SB_WIDTH,
        .height = SB_HEIGHT,
        .pixels = pixels,
        .emulated_nanoseconds = sb_ticks_to_nanoseconds(instance->gb, ticks),
    };
}

static unsigned sb_run_remote(SBInstance *instance, uint64_t *arrival);
static uint64_t sb_next_arrival(SBInstance *instance);

SBFrameView SBRunFrame(SBInstance *instance)
{
    if (!instance || !instance->gb) return (SBFrameView){0};
    // GB_run_frame's return value only covers the time since the core's last internal sync, a
    // fraction of a frame in turbo mode, so count the frame's ticks here instead.
    uint64_t ticks = 0;
    instance->has_run = true;
    instance->vblank = false;
    if (instance->remote && !instance->previewing) {
        uint64_t arrival = sb_next_arrival(instance);
        while (!instance->vblank) ticks += sb_run_remote(instance, &arrival);
    }
    while (!instance->vblank) {
        ticks += sb_run(instance);
    }
    if (instance->printer_connected) {
        sbp_advance(&instance->printer, sb_printer_time(instance, instance->ticks));
    }
    const uint32_t *pixels = sb_shown_pixels(instance);
    return sb_frame(instance, pixels, sb_shown_bordered_pixels(instance), ticks);
}

// Keeps the second console's finished picture, before it draws over it.
static void sb_keep_picture(struct SBCable *cable)
{
    SBInstance *second = cable->consoles[1];
    memcpy(cable->picture, sb_shown_pixels(second), sizeof(cable->picture));
    const uint32_t *bordered = sb_shown_bordered_pixels(second);
    cable->has_bordered_picture = bordered != NULL;
    if (bordered) memcpy(cable->bordered_picture, bordered, sizeof(cable->bordered_picture));
}

static void sb_cable_bit_start(GB_gameboy_t *gb, bool bit)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (instance->previewing) return;
    struct SBCable *cable = instance->cable;
    cable->bits[instance == cable->consoles[1]] = bit;
}

// The console driving the clock has finished a bit, and the other one shifts with it.
static bool sb_cable_bit_end(GB_gameboy_t *gb)
{
    SBInstance *instance = GB_get_user_data(gb);
    // SBRefreshFrame undoes this console's frame, but not what the other one would receive.
    if (instance->previewing) return true;
    struct SBCable *cable = instance->cable;
    int id = instance == cable->consoles[1];
    GB_gameboy_t *other = cable->consoles[!id]->gb;
    bool bit = GB_serial_get_data_bit(other);
    GB_serial_set_data_bit(other, cable->bits[id]);
    return bit;
}

// Linked consoles face each other, so each one's infrared light falls on the other's sensor. The
// core models the sensor: how long it takes to wake and how it tires of steady light.
static void sb_infrared_changed(GB_gameboy_t *gb, bool is_lit)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (instance->previewing || !instance->cable) return;
    struct SBCable *cable = instance->cable;
    GB_set_infrared_input(cable->consoles[instance == cable->consoles[0]]->gb, is_lit);
}

// The core reports no change when a reset puts the light out.
static void sb_sync_infrared(struct SBCable *cable)
{
    for (int i = 0; i < SB_LINKED_CONSOLES; i++) {
        GB_gameboy_t *gb = cable->consoles[i]->gb;
        bool is_lit = (gb->io_registers[GB_IO_RP] & 1) || gb->cart_ir;
        GB_set_infrared_input(cable->consoles[!i]->gb, is_lit);
    }
}

bool SBPlugCable(SBInstance *first, SBInstance *second)
{
    if (!first || !second || first == second || !first->gb || !second->gb) return false;
    if (first->cable || second->cable || first->remote || second->remote) return false;
    struct SBCable *cable = calloc(1, sizeof(*cable));
    if (!cable) return false;
    cable->consoles[0] = first;
    cable->consoles[1] = second;
    // Both have just finished a frame. Some games look for a partner once a frame, and two that look
    // at the same instant never find each other, so the second one gets half a frame ahead.
    cable->lead = SB_TICKS_PER_FRAME / 2 * (int64_t)GB_get_unmultiplied_clock_rate(second->gb);
    sb_keep_picture(cable);
    for (int i = 0; i < SB_LINKED_CONSOLES; i++) {
        SBInstance *instance = cable->consoles[i];
        bool printer_connected = instance->printer_connected;
        SBSetPrinterConnected(instance, false);
        instance->printer_connected = printer_connected;
        instance->cable = cable;
        GB_set_serial_transfer_bit_start_callback(instance->gb, sb_cable_bit_start);
        GB_set_serial_transfer_bit_end_callback(instance->gb, sb_cable_bit_end);
        GB_set_infrared_callback(instance->gb, sb_infrared_changed);
    }
    return true;
}

void SBUnplugCable(SBInstance *instance)
{
    if (!instance || !instance->cable) return;
    struct SBCable *cable = instance->cable;
    for (int i = 0; i < SB_LINKED_CONSOLES; i++) {
        cable->consoles[i]->cable = NULL;
        GB_set_infrared_callback(cable->consoles[i]->gb, NULL);
        GB_set_infrared_input(cable->consoles[i]->gb, false);
        SBSetPrinterConnected(cable->consoles[i], cable->consoles[i]->printer_connected);
    }
    free(cable);
}

bool SBHasCable(SBInstance *instance)
{
    return instance && instance->cable;
}

bool SBRunLinkedFrames(SBInstance *first, SBFrameView frames[SB_LINKED_CONSOLES])
{
    if (!first || !first->cable || first->cable->consoles[0] != first || !frames) return false;
    struct SBCable *cable = first->cable;
    SBInstance *second = cable->consoles[1];
    int64_t first_rate = GB_get_unmultiplied_clock_rate(first->gb);
    int64_t second_rate = GB_get_unmultiplied_clock_rate(second->gb);
    uint64_t ticks[SB_LINKED_CONSOLES] = {0};
    first->has_run = second->has_run = true;
    first->vblank = second->vblank = false;
    sb_sync_infrared(cable);
    while (!first->vblank) {
        if (cable->lead <= 0) {
            unsigned ran = sb_run(first);
            ticks[0] += ran;
            cable->lead += ran * second_rate;
            continue;
        }
        unsigned ran = sb_run(second);
        ticks[1] += ran;
        cable->lead -= ran * first_rate;
        if (second->vblank) {
            second->vblank = false;
            sb_keep_picture(cable);
        }
    }
    const uint32_t *pixels = sb_shown_pixels(first);
    frames[0] = sb_frame(first, pixels, sb_shown_bordered_pixels(first), ticks[0]);
    frames[1] = sb_frame(second, cable->picture, cable->has_bordered_picture ? cable->bordered_picture : NULL, ticks[1]);
    return true;
}

static uint64_t sb_remote_now(SBInstance *instance)
{
    // A Super Game Boy runs faster than the others.
    return instance->remote->line.ticks * (SB_REMOTE_RATE / 2) / GB_get_unmultiplied_clock_rate(instance->gb);
}

static uint64_t sb_next_arrival(SBInstance *instance)
{
    const SBRemoteLightPort *light = &instance->remote->light;
    if (light->change) return light->change(light->context, instance->remote->line.light_changes);
    const SBRemotePort *port = &instance->remote->port;
    uint64_t time;
    return port->next(port->context, sb_remote_now(instance), &time) ? time : UINT64_MAX;
}

static unsigned sb_run_remote(SBInstance *instance, uint64_t *arrival)
{
    GB_gameboy_t *gb = instance->gb;
    while (sb_remote_now(instance) >= *arrival) {
        if (instance->remote->light.change) {
            GB_set_infrared_input(gb, ++instance->remote->line.light_changes & 1);
            *arrival = sb_next_arrival(instance);
            continue;
        }
        const uint8_t *io = GB_get_direct_access(gb, GB_DIRECT_ACCESS_IO, NULL, NULL);
        bool is_waiting = (io[SB_IO_SC] & 0x81) == 0x80;
        // With its port off a console sends zeros, and one that drives the clock itself can't be driven.
        uint8_t mine = is_waiting ? io[SB_IO_SB] : io[SB_IO_SC] & 0x80 ? 0xff : 0;
        uint8_t others = instance->remote->port.arrived(instance->remote->port.context, mine);
        for (int bit = 7; is_waiting && bit >= 0; bit--) GB_serial_set_data_bit(gb, others >> bit & 1);
        *arrival = sb_next_arrival(instance);
    }
    return sb_run(instance);
}

static void sb_remote_bit_start(GB_gameboy_t *gb, bool bit)
{
    (void)bit;
    SBInstance *instance = GB_get_user_data(gb);
    if (instance->previewing) return;
    struct SBRemoteCable *cable = instance->remote;
    // A game that writes SC again before a byte is through starts a new one.
    if (cable->line.bits == 0 || cable->line.is_shifting) {
        const uint8_t *io = GB_get_direct_access(gb, GB_DIRECT_ACCESS_IO, NULL, NULL);
        SBRemoteTransfer transfer = {io[SB_IO_SB], sb_remote_now(instance)};
        cable->line.incoming = cable->port.started(cable->port.context, transfer);
        cable->line.bits = 8;
    }
    cable->line.is_shifting = true;
}

static bool sb_remote_bit_end(GB_gameboy_t *gb)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (instance->previewing || instance->remote->line.bits == 0) return true;
    struct SBRemoteLine *line = &instance->remote->line;
    line->is_shifting = false;
    return line->incoming >> --line->bits & 1;
}

static struct SBRemoteCable *sb_plug_remote(SBInstance *instance)
{
    if (!instance || !instance->gb || instance->cable || instance->remote) return NULL;
    struct SBRemoteCable *cable = calloc(1, sizeof(*cable));
    if (!cable) return NULL;
    bool printer_connected = instance->printer_connected;
    SBSetPrinterConnected(instance, false);
    instance->printer_connected = printer_connected;
    instance->remote = cable;
    return cable;
}

bool SBPlugRemoteCable(SBInstance *instance, SBRemotePort port)
{
    struct SBRemoteCable *cable = sb_plug_remote(instance);
    if (!cable) return false;
    cable->port = port;
    GB_set_serial_transfer_bit_start_callback(instance->gb, sb_remote_bit_start);
    GB_set_serial_transfer_bit_end_callback(instance->gb, sb_remote_bit_end);
    return true;
}

static void sb_remote_light_changed(GB_gameboy_t *gb, bool is_lit)
{
    SBInstance *instance = GB_get_user_data(gb);
    struct SBRemoteCable *remote = instance->remote;
    if (instance->previewing || remote->line.is_lit == is_lit) return;
    remote->line.is_lit = is_lit;
    remote->light.changed(remote->light.context, sb_remote_now(instance));
}

// With no cable in, a game that sends a byte gets all ones.
static void sb_unheard_bit_start(GB_gameboy_t *gb, bool bit)
{
    (void)bit;
    SBInstance *instance = GB_get_user_data(gb);
    if (!instance->previewing) instance->remote->light.sent(instance->remote->light.context);
}

static bool sb_unheard_bit_end(GB_gameboy_t *gb)
{
    (void)gb;
    return true;
}

bool SBFaceRemoteConsole(SBInstance *instance, SBRemoteLightPort port)
{
    struct SBRemoteCable *remote = sb_plug_remote(instance);
    if (!remote) return false;
    remote->light = port;
    GB_gameboy_t *gb = instance->gb;
    GB_set_infrared_input(gb, false);
    GB_set_infrared_callback(gb, sb_remote_light_changed);
    GB_set_serial_transfer_bit_start_callback(gb, sb_unheard_bit_start);
    GB_set_serial_transfer_bit_end_callback(gb, sb_unheard_bit_end);
    sb_remote_light_changed(gb, (gb->io_registers[GB_IO_RP] & 1) || gb->cart_ir);
    return true;
}

bool SBSensesInfrared(SBInstance *instance)
{
    if (!instance || !instance->gb) return false;
    // The same conditions as the core's ir_run.
    GB_gameboy_t *gb = instance->gb;
    if (gb->cartridge_type->mbc_type == GB_HUC1 && gb->huc1.ir_mode) return true;
    if (gb->cartridge_type->mbc_type == GB_HUC3 && gb->huc3.mode == 0xE) return true;
    return gb->model <= GB_MODEL_CGB_E && gb->cgb_mode && (gb->io_registers[GB_IO_RP] & 0xC0) == 0xC0;
}

void SBUnplugRemoteCable(SBInstance *instance)
{
    if (!instance || !instance->remote) return;
    if (instance->remote->light.change) {
        GB_set_infrared_callback(instance->gb, NULL);
        GB_set_infrared_input(instance->gb, false);
    }
    free(instance->remote);
    instance->remote = NULL;
    SBSetPrinterConnected(instance, instance->printer_connected);
}

bool SBHasRemoteCable(SBInstance *instance)
{
    return instance && instance->remote;
}

uint64_t SBRemoteTime(SBInstance *instance)
{
    return SBHasRemoteCable(instance) ? sb_remote_now(instance) : 0;
}

SBSnapshot *SBTakeSnapshot(SBInstance *instance, SBSnapshot *snapshot)
{
    if (!SBHasRemoteCable(instance)) return NULL;
    if (!snapshot) {
        size_t size = SBStateSize(instance);
        snapshot = malloc(sizeof(*snapshot) + size);
        if (!snapshot) return NULL;
        snapshot->size = size;
    }
    if (!SBSaveState(instance, snapshot->console, snapshot->size)) return NULL;
    snapshot->line = instance->remote->line;
    snapshot->ticks = instance->ticks;
    snapshot->knock_progress = instance->knock_progress;
    snapshot->color = instance->color;
    return snapshot;
}

bool SBRestoreSnapshot(SBInstance *instance, const SBSnapshot *snapshot)
{
    if (!SBHasRemoteCable(instance) || !snapshot) return false;
    if (!SBLoadState(instance, snapshot->console, snapshot->size)) return false;
    instance->remote->line = snapshot->line;
    if (instance->remote->light.change) GB_set_infrared_input(instance->gb, snapshot->line.light_changes & 1);
    instance->ticks = snapshot->ticks;
    sb_set_knock_progress(instance, snapshot->knock_progress);
    instance->color = snapshot->color;
    return true;
}

void SBFreeSnapshot(SBSnapshot *snapshot)
{
    free(snapshot);
}

void SBSetColorCorrection(SBInstance *instance, SBColorCorrection mode)
{
    if (!instance || !instance->gb) return;
    if (mode < SB_COLOR_CORRECTION_OFF || mode > SB_COLOR_CORRECTION_SOFT) return;
    instance->correction = mode;
    sb_apply_correction(instance);
}

void SBSetGBCColorsOnAGB(SBInstance *instance, bool enabled)
{
    if (!instance || !instance->gb) return;
    instance->gbc_colors_on_agb = enabled;
    sb_apply_correction(instance);
}

void SBSetDMGPalette(SBInstance *instance, SBDMGPalette palette)
{
    if (!instance || !instance->gb) return;
    if (palette < SB_DMG_PALETTE_GREY || palette > SB_DMG_PALETTE_GBL) return;
    instance->dmg_palette = palette;
    sb_apply_dmg_palette(instance);
}

void SBSetBootPalette(SBInstance *instance, const uint16_t colors[SB_PALETTE_COLORS])
{
    if (!instance || !instance->gb || !colors) return;
    memcpy(instance->boot_palette, colors, sizeof(instance->boot_palette));
    instance->dmg_palette = SB_DMG_PALETTE_BOOT;
    sb_apply_dmg_palette(instance);
}

void SBSetCustomPalette(SBInstance *instance, const uint32_t colors[SB_PALETTE_COLORS])
{
    if (!instance || !instance->gb || !colors) return;
    memcpy(instance->custom_palette, colors, sizeof(instance->custom_palette));
    instance->dmg_palette = SB_DMG_PALETTE_CUSTOM;
    sb_apply_dmg_palette(instance);
}

bool SBRefreshFrame(SBInstance *instance, SBFrameView *frame)
{
    if (!instance || !frame) return false;
    size_t size = SBStateSize(instance);
    uint8_t *state = malloc(size);
    if (!state) return false;
    if (!SBSaveState(instance, state, size)) {
        free(state);
        return false;
    }
    bool has_run = instance->has_run;
    // Sensor input is external to SameBoy's serialized state. A preview may trigger a shot,
    // so preserve its latched image alongside the core state.
    SBCameraCapture camera = instance->camera;
    // The printer's state is outside the core's too.
    SBGameBoyPrinter printer = instance->printer;
    uint64_t ticks = instance->ticks;
    size_t knock_progress = instance->knock_progress;
    SBColorExchange color = instance->color;
    instance->previewing = true;
    *frame = SBRunFrame(instance);
    bool restored = SBLoadState(instance, state, size);
    instance->previewing = false;
    instance->camera = camera;
    instance->printer = printer;
    instance->ticks = ticks;
    sb_set_knock_progress(instance, knock_progress);
    instance->color = color;
    instance->has_run = has_run;
    free(state);
    frame->emulated_nanoseconds = 0;
    return restored;
}

size_t SBDrainAudio(SBInstance *instance, SBStereoSample *output, size_t max_frames)
{
    if (!instance || !output || max_frames == 0) return 0;

    size_t count = 0;
    size_t read = atomic_load_explicit(&instance->audio_read, memory_order_relaxed);
    while (count < max_frames) {
        size_t write = atomic_load_explicit(&instance->audio_write, memory_order_acquire);
        if (read == write) break;
        output[count++] = instance->audio[read];
        read = (read + 1u) % SB_AUDIO_CAPACITY;
    }
    atomic_store_explicit(&instance->audio_read, read, memory_order_release);
    return count;
}

// SameBoy's third mode, GB_HIGHPASS_REMOVE_DC_OFFSET, isn't offered: in 1.0.5 it pairs each
// channel's DAC with another channel's NR51 routing bit, so with uneven routing it removes the
// wrong level and can itself add one.
void SBSetHighpassFilter(SBInstance *instance, SBHighpassFilter mode)
{
    if (!instance || !instance->gb) return;
    switch (mode) {
        case SB_HIGHPASS_OFF: GB_set_highpass_filter_mode(instance->gb, GB_HIGHPASS_OFF); break;
        case SB_HIGHPASS_ACCURATE: GB_set_highpass_filter_mode(instance->gb, GB_HIGHPASS_ACCURATE); break;
    }
}

double SBConsumeRumbleAmplitude(SBInstance *instance)
{
    if (!instance) return 0.0;
    uint64_t bits = atomic_exchange_explicit(&instance->rumble_bits, 0, memory_order_acq_rel);
    double amplitude = 0.0;
    memcpy(&amplitude, &bits, sizeof(amplitude));
    return amplitude;
}

size_t SBBatterySize(SBInstance *instance)
{
    if (!instance || !instance->gb) return 0;
    int size = GB_save_battery_size(instance->gb);
    return size > 0 ? (size_t)size : 0;
}

bool SBSaveBattery(SBInstance *instance, uint8_t *output, size_t size)
{
    if (!instance || !instance->gb) return false;
    size_t required = SBBatterySize(instance);
    if (required == 0) return true;
    if (!output || size < required) return false;
    return GB_save_battery_to_buffer(instance->gb, output, size) == 0;
}

void SBLoadBattery(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!instance || !instance->gb || !bytes || size == 0) return;
    // SameBoy copies a whole RTC trailer from after the cartridge RAM whenever the save is longer
    // than the RAM, even by one byte. The zeroed padding keeps that copy inside memory we own.
    uint8_t *padded = calloc(1, size + SB_BATTERY_READ_PADDING);
    if (!padded) return;
    memcpy(padded, bytes, size);
    GB_load_battery_from_buffer(instance->gb, padded, size);
    free(padded);
}

size_t SBStateSize(SBInstance *instance)
{
    if (!instance || !instance->gb) return 0;
    return GB_get_save_state_size(instance->gb);
}

bool SBSaveState(SBInstance *instance, uint8_t *output, size_t size)
{
    if (!instance || !instance->gb || !output) return false;
    size_t required = SBStateSize(instance);
    if (required == 0 || size < required) return false;
    GB_save_state_to_buffer(instance->gb, output);
    return true;
}

bool SBLoadState(SBInstance *instance, const uint8_t *bytes, size_t size)
{
    if (!instance || !instance->gb || !bytes || size == 0) return false;
    instance->has_run = true;
    if (GB_load_state_from_buffer(instance->gb, bytes, size) != 0) return false;
    // The printer is a separate device that a state doesn't hold, so it carries on: a print under
    // way comes out once, and prints not yet collected stay queued. The serial callbacks that
    // connect it sit outside SameBoy's state and stay attached.
    instance->camera.next_channel = 0;
    sb_set_knock_progress(instance, 0);
    instance->color.progress = 0;
    sb_apply_dmg_palette(instance);
    return true;
}

SBRegisters SBReadRegisters(SBInstance *instance)
{
    if (!instance || !instance->gb) return (SBRegisters){0};
    GB_registers_t *registers = GB_get_registers(instance->gb);
    return (SBRegisters){
        .a = registers->af >> 8, .f = registers->af & 0xff,
        .b = registers->bc >> 8, .c = registers->bc & 0xff,
        .d = registers->de >> 8, .e = registers->de & 0xff,
        .h = registers->hl >> 8, .l = registers->hl & 0xff,
        .sp = registers->sp, .pc = registers->pc,
    };
}

uint8_t SBReadMemory(SBInstance *instance, uint16_t addr)
{
    if (!instance || !instance->gb) return 0xff;
    return GB_safe_read_memory(instance->gb, addr);
}

// Each bit the game shifts out, most significant first; eight make a byte.
static void sb_serial_bit_callback(GB_gameboy_t *gb, bool bit)
{
    SBInstance *instance = GB_get_user_data(gb);
    if (!instance) return;
    instance->serial_byte = (uint8_t)(instance->serial_byte << 1) | (bit ? 1 : 0);
    if (++instance->serial_bits < 8) return;
    if (instance->serial_count < SB_SERIAL_CAPACITY) {
        instance->serial[instance->serial_count++] = instance->serial_byte;
    }
    instance->serial_bits = 0;
}

void SBCaptureSerial(SBInstance *instance, bool enabled)
{
    if (!instance || !instance->gb) return;
    GB_set_serial_transfer_bit_start_callback(instance->gb, enabled ? sb_serial_bit_callback : NULL);
    instance->serial_bits = 0;
}

size_t SBDrainSerial(SBInstance *instance, uint8_t *output, size_t max_bytes)
{
    if (!instance || !output) return 0;
    size_t count = instance->serial_count < max_bytes ? instance->serial_count : max_bytes;
    memcpy(output, instance->serial, count);
    memmove(instance->serial, instance->serial + count, instance->serial_count - count);
    instance->serial_count -= count;
    return count;
}

void SBReset(SBInstance *instance)
{
    if (!instance || !instance->gb) return;
    GB_reset(instance->gb);
    SBSetPrinterConnected(instance, instance->printer_connected);
    instance->camera.next_channel = 0;
    sb_set_knock_progress(instance, 0);
    instance->color.progress = 0;
    sb_apply_dmg_palette(instance);
    instance->has_run = false;
}

// GB_import_cheat reads codes with sscanf, which also accepts signs, spaces and "0x", and reads
// only the first nine digits of a longer Game Genie code. Only hex digits and dashes reach it,
// starting and ending with a digit: 8 digits and no dashes (GameShark), or 6 or 9 (Game Genie).
static bool sb_cheat_has_code_shape(const char *code)
{
    if (!code) return false;
    size_t length = strlen(code);
    if (length == 0 || length > 16) return false;
    if (!isxdigit((unsigned char)code[0]) || !isxdigit((unsigned char)code[length - 1])) return false;
    size_t digits = 0;
    size_t dashes = 0;
    for (size_t i = 0; i < length; i++) {
        if (isxdigit((unsigned char)code[i])) digits++;
        else if (code[i] == '-') dashes++;
        else return false;
    }
    if (digits == 8) return dashes == 0;
    return digits == 6 || digits == 9;
}

bool SBCheckCheat(const char *code)
{
    if (!sb_cheat_has_code_shape(code)) return false;
    GB_gameboy_t *allocation = GB_alloc();
    if (!allocation) return false;
    GB_gameboy_t *gb = GB_init(allocation, GB_MODEL_DMG_B);
    if (!gb) {
        GB_dealloc(allocation);
        return false;
    }
    bool readable = GB_import_cheat(gb, code, "", false) != NULL;
    GB_dealloc(gb);
    return readable;
}

bool SBSetCheats(SBInstance *instance, const char *const *codes, size_t count)
{
    if (!instance || !instance->gb || (count > 0 && !codes)) return false;
    for (size_t i = 0; i < count; i++) {
        if (!sb_cheat_has_code_shape(codes[i])) return false;
    }
    GB_gameboy_t *gb = instance->gb;
    // Adding a cheat can move SameBoy's list, so keep the old entries' own pointers.
    size_t previous_count = 0;
    const GB_cheat_t *const *current = GB_get_cheats(gb, &previous_count);
    const GB_cheat_t **previous = previous_count ? malloc(previous_count * sizeof(*previous)) : NULL;
    const GB_cheat_t **added = count ? calloc(count, sizeof(*added)) : NULL;
    if ((previous_count && !previous) || (count && !added)) {
        free(previous);
        free(added);
        return false;
    }
    if (previous_count) memcpy(previous, current, previous_count * sizeof(*previous));
    bool imported = true;
    for (size_t i = 0; i < count && imported; i++) {
        added[i] = GB_import_cheat(gb, codes[i], "", true);
        imported = added[i] != NULL;
    }
    const GB_cheat_t **removed = imported ? previous : added;
    size_t removed_count = imported ? previous_count : count;
    for (size_t i = 0; i < removed_count; i++) {
        if (removed[i]) GB_remove_cheat(gb, removed[i]);
    }
    free(previous);
    free(added);
    return imported;
}

void SBSetCheatsEnabled(SBInstance *instance, bool enabled)
{
    if (!instance || !instance->gb) return;
    GB_set_cheats_enabled(instance->gb, enabled);
}
