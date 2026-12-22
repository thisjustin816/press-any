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
MGFrameView MGRunFrame(MGInstance *instance);
/// 48 kHz stereo, oldest first.
size_t MGDrainAudio(MGInstance *instance, MGStereoSample *output, size_t max_frames);
void MGReset(MGInstance *instance);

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
