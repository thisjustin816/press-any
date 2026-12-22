#ifndef MGBA_BRIDGE_H
#define MGBA_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One Game Boy Advance on mGBA. An instance belongs to one thread at a time.
typedef struct MGInstance MGInstance;

#define MG_RGB555_COLORS 32768
#define MG_SUNLIGHT_LEVELS 10
#define MG_LINKED_CONSOLES 2

typedef struct {
    bool up, down, left, right, a, b, l, r, start, select;
} MGInputState;

typedef struct {
    int16_t left, right;
} MGStereoSample;

typedef struct {
    uint32_t width, height;
    /// BGRA8888, opaque. Valid until the next call on the instance.
    const uint32_t *pixels;
    uint64_t emulated_nanoseconds;
} MGFrameView;

MGInstance *MGCreate(void);
void MGDestroy(MGInstance *instance);

/// Whether the image has a Game Boy Advance cartridge header.
bool MGIsROM(const uint8_t *data, size_t size);
/// Copies the image and starts it with an empty save. mGBA's own BIOS replacement runs the game,
/// so no BIOS image is needed. Load once per instance.
bool MGLoadROM(MGInstance *instance, const uint8_t *data, size_t size);

/// Replaces the save with a copy of this one and restarts the game.
bool MGLoadSave(MGInstance *instance, const uint8_t *data, size_t size);
/// Zero until the game first uses its save memory.
size_t MGSaveSize(MGInstance *instance);
bool MGCopySave(MGInstance *instance, uint8_t *output, size_t size);

void MGSetInput(MGInstance *instance, MGInputState input);
/// Runs an unlinked console. A linked one gives an empty frame.
MGFrameView MGRunFrame(MGInstance *instance);

/// Puts a link cable between two consoles with games loaded, the first as player 1. Until it is
/// unplugged, both belong to one thread, run only through MGRunLinkedFrames, and make and load no
/// states, since one console's state would leave the two out of step.
bool MGPlugCable(MGInstance *first, MGInstance *second);
/// Frees both consoles, called on either. Destroying a console unplugs it too.
void MGUnplugCable(MGInstance *instance);
bool MGHasCable(MGInstance *instance);
/// Runs both consoles until player 1 finishes a frame. The second console's picture is its latest
/// finished one. False if the consoles only wait for each other.
bool MGRunLinkedFrames(MGInstance *first, MGFrameView frames[MG_LINKED_CONSOLES]);

/// The far end of a cable to a console on another device. Called while MGRunFrame runs. Times are
/// cycles since the cable went in. A value is what a console sends in one transfer, all ones when it
/// takes no part.
typedef struct MGRemoteTransfer {
    uint32_t value;
    /// mGBA's number for the serial port mode.
    int32_t mode;
    uint64_t time;
} MGRemoteTransfer;
typedef struct MGRemotePort {
    void *context;
    /// This console starts a transfer. Returns the other console's side of it.
    uint32_t (*started)(void *context, MGRemoteTransfer transfer);
    /// The mode of the other console's next transfer and when it reaches this one, or false if none
    /// is known.
    bool (*next)(void *context, uint64_t now, MGRemoteTransfer *transfer);
    /// The transfer `next` gave arrives and gets this console's side. Returns the other's.
    uint32_t (*arrived)(void *context, uint32_t value);
} MGRemotePort;
/// Connects a console to another device's as player 0 or 1. It still runs through MGRunFrame.
bool MGPlugRemoteCable(MGInstance *instance, int player, MGRemotePort port);
void MGUnplugRemoteCable(MGInstance *instance);
bool MGHasRemoteCable(MGInstance *instance);
/// The console's serial port mode, and what it takes the other console's to be.
int MGRemoteMode(MGInstance *instance);
void MGSetOtherRemoteMode(MGInstance *instance, int mode);
uint64_t MGRemoteTime(MGInstance *instance);
/// A copy of a console with a remote cable, quick enough to take on every frame. It includes the
/// save and the cable, but no picture.
typedef struct MGSnapshot MGSnapshot;
/// Reuses `snapshot` unless it is NULL. NULL if memory runs out.
MGSnapshot *MGTakeSnapshot(MGInstance *instance, MGSnapshot *snapshot);
bool MGRestoreSnapshot(MGInstance *instance, const MGSnapshot *snapshot);
void MGFreeSnapshot(MGSnapshot *snapshot);

/// Colors every picture from now on through a copy of the table, which has MG_RGB555_COLORS entries
/// of 0xAARRGGBB, red in the index's low bits. NULL shows the game's own colors. False if memory
/// runs out.
bool MGSetColorTable(MGInstance *instance, const uint32_t *table);
/// The current picture in the current colors. After a state loads, that is the loaded game's, drawn
/// on a frame that is then undone, without sound or rumble.
bool MGRefreshFrame(MGInstance *instance, MGFrameView *frame);
/// 48 kHz stereo, oldest first.
size_t MGDrainAudio(MGInstance *instance, MGStereoSample *output, size_t max_frames);

/// Whether the cartridge has the sensor, which mGBA goes by the game code for.
bool MGHasTiltSensor(MGInstance *instance);
bool MGHasTurnSensor(MGInstance *instance);
bool MGHasLightSensor(MGInstance *instance);
/// Tilt in g: x grows as the screen's right edge goes down, and y as its bottom edge does.
void MGSetTilt(MGInstance *instance, double x, double y);
/// How fast the console turns clockwise in the screen's plane, in radians a second.
void MGSetTurn(MGInstance *instance, double rate);
/// The sunlight the sensor sees, from 0 for darkness to MG_SUNLIGHT_LEVELS for the strongest sun.
void MGSetSunlight(MGInstance *instance, unsigned level);
/// The share of the last frame the cartridge's motor ran, from 0 to 1, once per frame.
double MGConsumeRumble(MGInstance *instance);

void MGReset(MGInstance *instance);

/// One cheat's codes, one string each, which apply together and in order.
typedef struct {
    const char *const *codes;
    size_t count;
} MGCheat;

/// The index of the first code that doesn't read, or the count when they all do. Takes GameShark,
/// Action Replay, CodeBreaker and address:value codes. A cheat that ends partway through a longer
/// code fails at its last one.
size_t MGCheckCheat(MGCheat cheat);
/// Replaces the cheats, from the next frame. False leaves them as they were.
bool MGSetCheats(MGInstance *instance, const MGCheat *cheats, size_t count);
/// A byte of the game's memory, for tests.
uint8_t MGReadMemory(MGInstance *instance, uint32_t address);

/// Makes a state, which holds the console and the save, and returns its size, or zero on failure.
/// MGCopyState then reads it.
size_t MGMakeState(MGInstance *instance);
bool MGCopyState(MGInstance *instance, uint8_t *output, size_t size);
/// On failure the game keeps running as it was.
bool MGLoadState(MGInstance *instance, const uint8_t *data, size_t size);

#ifdef __cplusplus
}
#endif

#endif
