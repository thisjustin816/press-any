#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SBInstance SBInstance;

typedef enum {
    SB_MODEL_DMG,
    SB_MODEL_CGB,
    SB_MODEL_MGB,
    SB_MODEL_SGB,
    SB_MODEL_SGB2,
    SB_MODEL_AGB,
    SB_MODEL_GBP,
} SBModel;

typedef enum {
    SB_COLOR_CORRECTION_OFF,
    SB_COLOR_CORRECTION_ACCURATE,
    SB_COLOR_CORRECTION_BALANCED,
    SB_COLOR_CORRECTION_BOOST_CONTRAST,
    SB_COLOR_CORRECTION_REDUCE_CONTRAST,
    SB_COLOR_CORRECTION_LOW_CONTRAST,
    /// Modern Accurate made softer (SBSoftenColor). Only Game Boy Color colors soften: a Game Boy's
    /// palette and a Super Game Boy's colors are as Modern Accurate shows them.
    SB_COLOR_CORRECTION_SOFT,
} SBColorCorrection;

typedef enum {
    SB_DMG_PALETTE_GREY,
    SB_DMG_PALETTE_DMG,
    SB_DMG_PALETTE_MGB,
    SB_DMG_PALETTE_GBL,
    // Set with SBSetBootPalette and SBSetCustomPalette.
    SB_DMG_PALETTE_BOOT,
    SB_DMG_PALETTE_CUSTOM,
} SBDMGPalette;

// Four background, four OBJ0 and four OBJ1 colors, each in Game Boy shade order (0-3).
#define SB_PALETTE_COLORS 12

typedef struct {
    bool up;
    bool down;
    bool left;
    bool right;
    bool a;
    bool b;
    bool start;
    bool select;
} SBInputState;

typedef struct {
    uint32_t width;
    uint32_t height;
    const uint32_t *pixels;
    /// The same picture inside its Super Game Boy border, SB_BORDERED_WIDTH by SB_BORDERED_HEIGHT,
    /// or NULL when no border shows.
    const uint32_t *bordered_pixels;
    uint64_t emulated_nanoseconds;
} SBFrameView;

typedef struct {
    int16_t left;
    int16_t right;
} SBStereoSample;

/// SameBoy's high-pass filter on the audio output. A real Game Boy passes its sound through an
/// output capacitor, which removes the constant level a channel left on at volume 0 holds.
typedef enum {
    /// The emulated output as the APU produces it, including any constant level.
    SB_HIGHPASS_OFF,
    /// Models the hardware's output capacitor. The default.
    SB_HIGHPASS_ACCURATE,
} SBHighpassFilter;

typedef struct {
    uint8_t a, f, b, c, d, e, h, l;
    uint16_t sp, pc;
} SBRegisters;

/// Every model renders 160x144. SBSetBorderShown adds the picture with a border.
SBInstance *SBCreate(SBModel model);
void SBDestroy(SBInstance *instance);

/// The picture a Super Game Boy sends a television, with the game's in the middle.
#define SB_BORDERED_WIDTH 256u
#define SB_BORDERED_HEIGHT 224u
/// The size of a border a game sent, as the core keeps it.
#define SB_BORDER_BYTES 10368u

/// Whether frames also come with their border. A Super Game Boy draws its own until the game sends
/// one; other hardware shows one only once SBSetCapturedBorder supplies it. Loading an image keeps
/// this but drops the captured border.
void SBSetBorderShown(SBInstance *instance, bool shown);
/// The border for hardware games don't send one to. Ignored on a Super Game Boy.
void SBSetCapturedBorder(SBInstance *instance, const uint8_t border[SB_BORDER_BYTES]);
/// Runs a game on a Super Game Boy 2 of its own, with its boot ROM, until it sends a border or
/// max_frames pass. Uses no instance, so any thread can call it. Returns false when none came.
bool SBCaptureBorder(const uint8_t *rom, size_t rom_size, const uint8_t *boot_rom, size_t boot_rom_size,
                     unsigned max_frames, uint8_t border[SB_BORDER_BYTES]);

bool SBLoadBootROM(SBInstance *instance, const uint8_t *bytes, size_t size);
bool SBLoadROM(SBInstance *instance, const uint8_t *bytes, size_t size);
/// Runs the boot ROM to its hand-off without drawing it and drops its audio, so the game starts in the
/// state the boot ROM leaves it, minus the logo. If nothing has run since the image was loaded,
/// fast_boot_rom (optional) replaces the loaded boot ROM first: a variant that reaches the same
/// hand-off without the animation, such as SameBoy's cgb_boot_fast. Returns false if the boot ROM
/// did not finish within a bounded amount of emulated time.
bool SBSkipBootROM(SBInstance *instance, const uint8_t *fast_boot_rom, size_t fast_boot_rom_size);

void SBSetInput(SBInstance *instance, SBInputState input);
SBFrameView SBRunFrame(SBInstance *instance);

#define SB_LINKED_CONSOLES 2
/// Puts a link cable between two consoles with games loaded, taking the place of their printers.
/// Until it is unplugged, both belong to one thread and run only through SBRunLinkedFrames.
bool SBPlugCable(SBInstance *first, SBInstance *second);
/// Frees both consoles, called on either. Destroying a console unplugs it too.
void SBUnplugCable(SBInstance *instance);
bool SBHasCable(SBInstance *instance);
/// Runs both consoles until the first finishes a frame. The second one's picture is its latest
/// finished one.
bool SBRunLinkedFrames(SBInstance *first, SBFrameView frames[SB_LINKED_CONSOLES]);

/// The far end of a cable to a console on another device. Called while SBRunFrame runs. Times count
/// SB_REMOTE_RATE a second since the cable went in, on every model.
#define SB_REMOTE_RATE 8388608u
typedef struct SBRemoteTransfer {
    uint8_t value;
    uint64_t time;
} SBRemoteTransfer;
typedef struct SBRemotePort {
    void *context;
    /// This console starts sending a byte. Returns the other console's.
    uint8_t (*started)(void *context, SBRemoteTransfer transfer);
    /// When the other console's next byte reaches this one, or false if none is known.
    bool (*next)(void *context, uint64_t now, uint64_t *time);
    /// That byte arrives and gets this console's. Returns the other's.
    uint8_t (*arrived)(void *context, uint8_t value);
} SBRemotePort;
/// Connects a console to another device's, taking the place of its printer. It still runs through
/// SBRunFrame.
bool SBPlugRemoteCable(SBInstance *instance, SBRemotePort port);
/// The infrared light between a console and one on another device, whose clocks run together.
typedef struct SBRemoteLightPort {
    void *context;
    /// This console's light goes on or out, starting from dark.
    void (*changed)(void *context, uint64_t time);
    /// When the other console's light next changes, from the one after `count` changes on, or
    /// UINT64_MAX if no change is known. It starts out dark.
    uint64_t (*change)(void *context, uint64_t count);
    /// This console's game sends a byte, which goes nowhere.
    void (*sent)(void *context);
} SBRemoteLightPort;
/// Points a console at another device's, in place of a cable, with SBRemoteTime at 0.
bool SBFaceRemoteConsole(SBInstance *instance, SBRemoteLightPort port);
/// Whether the game has its infrared sensor on.
bool SBSensesInfrared(SBInstance *instance);
/// Takes out the cable or ends SBFaceRemoteConsole.
void SBUnplugRemoteCable(SBInstance *instance);
bool SBHasRemoteCable(SBInstance *instance);
uint64_t SBRemoteTime(SBInstance *instance);
/// A copy of a console with a remote cable, quick enough to take on every frame. It includes the
/// save and the cable, but no picture.
typedef struct SBSnapshot SBSnapshot;
/// Reuses `snapshot` unless it is NULL. NULL if memory runs out.
SBSnapshot *SBTakeSnapshot(SBInstance *instance, SBSnapshot *snapshot);
bool SBRestoreSnapshot(SBInstance *instance, const SBSnapshot *snapshot);
void SBFreeSnapshot(SBSnapshot *snapshot);

void SBSetColorCorrection(SBInstance *instance, SBColorCorrection mode);
/// What Soft makes of a Modern Accurate color, both 0xAARRGGBB: in OKLab, chroma at 0.80 and
/// lightness raised to the power 0.92, so black and white stay and the middle tones lift.
uint32_t SBSoftenColor(uint32_t argb);
#define SB_RGB555_COLORS 32768
/// Every RGB555 color, red in the low bits, as a Game Boy Advance's screen shows it with the
/// correction, 0xAARRGGBB. `table` holds SB_RGB555_COLORS. False if memory runs out.
bool SBFillAdvanceColorTable(uint32_t *table, SBColorCorrection correction);
/// These three change only DMG render colors.
/// CGB and Super Game Boy hardware ignore this setting. Emulated palette RAM and state bytes are unchanged.
void SBSetDMGPalette(SBInstance *instance, SBDMGPalette palette);
/// Shows a Game Boy Color boot ROM palette: RGB555 colors that go through color correction. The LCD
/// is white while off.
void SBSetBootPalette(SBInstance *instance, const uint16_t colors[SB_PALETTE_COLORS]);
/// Shows RGB888 colors exactly as given. The LCD shows the lightest background color while off.
void SBSetCustomPalette(SBInstance *instance, const uint32_t colors[SB_PALETTE_COLORS]);
/// On a Game Boy Advance or Game Boy Player, colors the picture as a Game Boy Color's screen
/// would, with the same color correction, instead of as the darker Game Boy Advance screen. The
/// emulated hardware doesn't change. Other models ignore it.
void SBSetGBCColorsOnAGB(SBInstance *instance, bool enabled);
/// Renders a temporary frame, restoring gameplay state and suppressing audio and rumble.
bool SBRefreshFrame(SBInstance *instance, SBFrameView *frame);
size_t SBDrainAudio(SBInstance *instance, SBStereoSample *output, size_t max_frames);
/// Kept through reset and state loads.
void SBSetHighpassFilter(SBInstance *instance, SBHighpassFilter mode);
double SBConsumeRumbleAmplitude(SBInstance *instance);

bool SBHasCamera(SBInstance *instance);
/// Whether the cartridge reads tilt, as MBC7 games such as Kirby Tilt 'n' Tumble do.
bool SBHasAccelerometer(SBInstance *instance);
/// Tilt in g along the screen's axes, read by the cartridge when the game next latches it. Kept
/// through resets and state loads until changed.
void SBSetAccelerometer(SBInstance *instance, double x, double y);
/// Copies 128*112 luminance bytes for the next shot; NULL with size zero clears sensor images.
/// Invalid sizes leave the current image alone. Serialized with all other instance calls.
bool SBSetCameraFrame(SBInstance *instance, const uint8_t *bytes, size_t size);
/// Copies 128*112 interleaved RGB888 pixels. Ordinary shots use brightness; Photo! DX's
/// version-1 SRAM handshake selects a channel from a source image held across red/green/blue.
/// NULL with size zero clears sensor images and any held RGB sequence.
bool SBSetCameraRGBFrame(SBInstance *instance, const uint8_t *bytes, size_t size);

size_t SBBatterySize(SBInstance *instance);
bool SBSaveBattery(SBInstance *instance, uint8_t *output, size_t size);
void SBLoadBattery(SBInstance *instance, const uint8_t *bytes, size_t size);

size_t SBStateSize(SBInstance *instance);
bool SBSaveState(SBInstance *instance, uint8_t *output, size_t size);
bool SBLoadState(SBInstance *instance, const uint8_t *bytes, size_t size);

#define SB_PRINTER_MAX_PIXELS (160u * 200u)
typedef struct {
    const uint8_t *luminance;
    uint8_t height, top_margin, bottom_margin, exposure;
    /// A later copy of the same Print, fed on the same paper after the copy before it.
    bool follows_copy;
} SBPrinterOutput;

/// Attachment changes, resets and state loads clear the host queue. Calls use the core's serialized worker.
/// SameBoy flips a key for a few scanlines after each change, as a button's contacts do, unless
/// this turns it off. Input applied once per frame then lands as one clean change. Kept through
/// resets and state loads.
void SBSetJoypadBouncing(SBInstance *instance, bool enabled);
void SBSetPrinterConnected(SBInstance *instance, bool connected);
typedef enum { SB_PRINTER_IDLE, SB_PRINTER_RECEIVING, SB_PRINTER_PRINTING } SBPrinterActivity;
SBPrinterActivity SBGetPrinterActivity(SBInstance *instance);
/// Removes the oldest completed command. Pixels stay valid until the next pop, attachment change
/// or destruction. Copy them before another core operation; the callback's stack buffer never escapes.
bool SBPopPrinterOutput(SBInstance *instance, SBPrinterOutput *output);
/// Returns and clears the queue-overflow flag.
bool SBConsumePrinterOverflow(SBInstance *instance);

/// What the printer made of the game's traffic: each packet with the status it answered (a status
/// poll only when its answer changed), and packets it dropped. `kind` is 0 packet, 1 timeout,
/// 2 idle reset, 3 lost sync. `ignored` marks data sent while printing, which the printer drops
/// without an error. The newest 64 are kept; attachment changes, resets and state loads clear them.
typedef struct {
    double seconds;
    uint8_t kind, command, compression, status;
    uint16_t length;
    bool checksum_ok, ignored;
} SBPrinterEvent;
bool SBPopPrinterEvent(SBInstance *instance, SBPrinterEvent *event);

/// Sets what a game reads after knocking at 0xFF64, one byte per read; docs/app-detection.md has the
/// exchange. An empty answer turns it off, which is how an instance starts. Returns false when the
/// answer is too long.
#define SB_KNOCK_ANSWER_MAX 64u
bool SBSetKnockAnswer(SBInstance *instance, const uint8_t *bytes, size_t size);

/// The colors the game last gave the on-screen controller at 0xFF64, or false when it hasn't.
/// Games are only heard while an answer to their knock is set. State loads and resets keep them.
#define SB_CONTROLLER_COLORS_SIZE 6u
bool SBGetControllerColors(const SBInstance *instance, uint8_t colors[SB_CONTROLLER_COLORS_SIZE]);

void SBReset(SBInstance *instance);

/// Whether SameBoy reads code as a Game Genie (XXX-XXX or XXX-XXX-XXX) or GameShark (01VVAAAA)
/// code. Needs no instance and applies nothing.
bool SBCheckCheat(const char *code);
/// Replaces every cheat with these codes. If any code doesn't read, nothing changes and this
/// returns false.
bool SBSetCheats(SBInstance *instance, const char *const *codes, size_t count);
/// Turns the cheats on or off as a whole, keeping them.
void SBSetCheatsEnabled(SBInstance *instance, bool enabled);

/// For the accuracy harness: test ROMs report their results in CPU registers (Mooneye, SameSuite),
/// as text sent out of the serial port with no link partner, or in cartridge RAM (Blargg).
SBRegisters SBReadRegisters(SBInstance *instance);
/// Reads the byte the CPU would see at addr, without side effects.
uint8_t SBReadMemory(SBInstance *instance, uint16_t addr);
void SBCaptureSerial(SBInstance *instance, bool enabled);
size_t SBDrainSerial(SBInstance *instance, uint8_t *output, size_t max_bytes);

#ifdef __cplusplus
}
#endif
