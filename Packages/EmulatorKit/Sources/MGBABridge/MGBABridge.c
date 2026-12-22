#include "MGBABridge.h"

#include <mgba-util/audio-buffer.h>
#include <mgba-util/audio-resampler.h>
#include <mgba-util/memory.h>
#include <mgba-util/vfs.h>
#include <mgba/core/core.h>
#include <mgba/core/log.h>
#include <mgba/core/serialize.h>
#include <mgba/core/timing.h>
#include <mgba/core/version.h>
#include <mgba/gba/core.h>
#include <mgba/internal/gba/gba.h>
#include <mgba/internal/gba/input.h>

#include <pthread.h>

#define MG_WIDTH 240u
#define MG_HEIGHT 160u
#define MG_SAMPLE_RATE 48000u
#define MG_AUDIO_CAPACITY 32768u
#define MG_MAXIMUM_ROM_SIZE 0x02000000u

// mGBA's build generates these. The core only links against them.
const char *const binaryName = "mgba";
const char *const projectName = "mGBA";
const char *const projectVersion = "0.11.0";

struct MGInstance {
    // First, so mGBA's stream callbacks can recover the instance.
    struct mAVStream stream;
    struct mCore *core;
    /// Owned by the core. Holds the save, and after it a cartridge clock's registers.
    struct VFile *save;
    struct VFile *state;
    struct mAudioBuffer output;
    struct mAudioResampler resampler;
    uint64_t nanosecond_remainder;
    mColor pixels[MG_WIDTH * MG_HEIGHT];
    uint32_t display_pixels[MG_WIDTH * MG_HEIGHT];
};

static void mg_discard_log(struct mLogger *logger, int category, enum mLogLevel level, const char *format, va_list args)
{
    (void)logger; (void)category; (void)level; (void)format; (void)args;
}

// mGBA prints to standard output without a logger.
static struct mLogger mg_logger = {.log = mg_discard_log};
static pthread_once_t mg_once = PTHREAD_ONCE_INIT;

static void mg_set_up(void)
{
    mLogSetDefaultLogger(&mg_logger);
}

// A game picks its own output rate, and can change it while it runs. Samples made at the old rate
// are resampled before the new one applies.
static void mg_audio_rate_changed(struct mAVStream *stream, unsigned rate)
{
    MGInstance *instance = (MGInstance *)stream;
    if (instance->resampler.sourceRate == rate) return;
    mAudioResamplerProcess(&instance->resampler);
    mAudioResamplerSetSource(&instance->resampler, instance->core->getAudioBuffer(instance->core), rate, true);
}

static void mg_resample_audio(MGInstance *instance)
{
    // A state can bring back another rate without the callback.
    mg_audio_rate_changed(&instance->stream, instance->core->audioSampleRate(instance->core));
    mAudioResamplerProcess(&instance->resampler);
}

MGInstance *MGCreate(void)
{
    pthread_once(&mg_once, mg_set_up);
    MGInstance *instance = calloc(1, sizeof(*instance));
    if (!instance) return NULL;
    struct mCore *core = GBACoreCreate();
    if (!core) {
        free(instance);
        return NULL;
    }
    if (!core->init(core)) {
        free(core);
        free(instance);
        return NULL;
    }
    instance->core = core;
    mCoreInitConfig(core, NULL);
    // Leaving useBios off keeps mGBA from looking for a BIOS file.
    struct mCoreOptions options = {.useBios = false, .volume = 0x100};
    mCoreConfigLoadDefaults(&core->config, &options);
    mCoreLoadForeignConfig(core, &core->config);
    core->setVideoBuffer(core, instance->pixels, MG_WIDTH);

    mAudioBufferInit(&instance->output, MG_AUDIO_CAPACITY, 2);
    mAudioResamplerInit(&instance->resampler, mINTERPOLATOR_SINC);
    mAudioResamplerSetSource(&instance->resampler, core->getAudioBuffer(core), core->audioSampleRate(core), true);
    mAudioResamplerSetDestination(&instance->resampler, &instance->output, MG_SAMPLE_RATE);
    instance->stream.audioRateChanged = mg_audio_rate_changed;
    core->setAVStream(core, &instance->stream);
    return instance;
}

void MGDestroy(MGInstance *instance)
{
    if (!instance) return;
    if (instance->state) instance->state->close(instance->state);
    mAudioResamplerDeinit(&instance->resampler);
    mAudioBufferDeinit(&instance->output);
    mCoreConfigDeinit(&instance->core->config);
    // Closes the image and the save too.
    instance->core->deinit(instance->core);
    free(instance);
}

bool MGIsROM(const uint8_t *data, size_t size)
{
    if (!data || size < sizeof(struct GBACartridge) || size > MG_MAXIMUM_ROM_SIZE) return false;
    struct VFile *file = VFileFromConstMemory(data, size);
    if (!file) return false;
    bool result = GBAIsROM(file);
    file->close(file);
    return result;
}

static bool mg_attach_save(MGInstance *instance, const uint8_t *data, size_t size)
{
    struct VFile *save = VFileMemChunk(data, size);
    if (!save) return false;
    if (!instance->core->loadSave(instance->core, save)) {
        save->close(save);
        return false;
    }
    instance->save = save;
    return true;
}

bool MGLoadROM(MGInstance *instance, const uint8_t *data, size_t size)
{
    if (!instance || instance->save || !MGIsROM(data, size)) return false;
    struct VFile *image = VFileMemChunk(data, size);
    if (!image) return false;
    if (!instance->core->loadROM(instance->core, image)) {
        image->close(image);
        return false;
    }
    if (!mg_attach_save(instance, NULL, 0)) return false;
    MGReset(instance);
    return true;
}

bool MGLoadSave(MGInstance *instance, const uint8_t *data, size_t size)
{
    if (!instance || !instance->save || !mg_attach_save(instance, data, size)) return false;
    MGReset(instance);
    return true;
}

size_t MGSaveSize(MGInstance *instance)
{
    if (!instance || !instance->save) return 0;
    ssize_t size = instance->save->size(instance->save);
    return size > 0 ? (size_t)size : 0;
}

static bool mg_copy_file(struct VFile *file, uint8_t *output, size_t size)
{
    return file && output && file->seek(file, 0, SEEK_SET) == 0 && file->read(file, output, size) == (ssize_t)size;
}

bool MGCopySave(MGInstance *instance, uint8_t *output, size_t size)
{
    return instance && mg_copy_file(instance->save, output, size);
}

void MGSetInput(MGInstance *instance, MGInputState input)
{
    if (!instance) return;
    uint32_t keys = 0;
    if (input.a) keys |= 1u << GBA_KEY_A;
    if (input.b) keys |= 1u << GBA_KEY_B;
    if (input.select) keys |= 1u << GBA_KEY_SELECT;
    if (input.start) keys |= 1u << GBA_KEY_START;
    if (input.right) keys |= 1u << GBA_KEY_RIGHT;
    if (input.left) keys |= 1u << GBA_KEY_LEFT;
    if (input.up) keys |= 1u << GBA_KEY_UP;
    if (input.down) keys |= 1u << GBA_KEY_DOWN;
    if (input.r) keys |= 1u << GBA_KEY_R;
    if (input.l) keys |= 1u << GBA_KEY_L;
    instance->core->setKeys(instance->core, keys);
}

MGFrameView MGRunFrame(MGInstance *instance)
{
    if (!instance || !instance->save) return (MGFrameView){0};
    struct mCore *core = instance->core;
    int32_t start = mTimingCurrentTime(core->timing);
    core->runFrame(core);
    // The clock wraps, and a minimal core keeps no wider one.
    uint32_t cycles = (uint32_t)mTimingCurrentTime(core->timing) - (uint32_t)start;
    mg_resample_audio(instance);

    // The core draws red in the low byte and leaves the high one unused.
    for (size_t i = 0; i < MG_WIDTH * MG_HEIGHT; i++) {
        uint32_t pixel = instance->pixels[i];
        instance->display_pixels[i] =
            0xff000000u | ((pixel & 0xffu) << 16) | (pixel & 0xff00u) | ((pixel >> 16) & 0xffu);
    }

    uint64_t scaled = cycles * 1000000000ull + instance->nanosecond_remainder;
    instance->nanosecond_remainder = scaled % GBA_ARM7TDMI_FREQUENCY;
    return (MGFrameView){
        .width = MG_WIDTH,
        .height = MG_HEIGHT,
        .pixels = instance->display_pixels,
        .emulated_nanoseconds = scaled / GBA_ARM7TDMI_FREQUENCY,
    };
}

size_t MGDrainAudio(MGInstance *instance, MGStereoSample *output, size_t max_frames)
{
    if (!instance || !output || max_frames == 0) return 0;
    size_t count = mAudioBufferRead(&instance->output, (int16_t *)output, max_frames);
    // A full output left samples waiting in the core.
    mAudioResamplerProcess(&instance->resampler);
    return count;
}

void MGReset(MGInstance *instance)
{
    if (!instance || !instance->save) return;
    instance->core->reset(instance->core);
}

size_t MGMakeState(MGInstance *instance)
{
    if (!instance || !instance->save) return 0;
    if (instance->state) instance->state->close(instance->state);
    instance->state = VFileMemChunk(NULL, 0);
    if (!instance->state) return 0;
    if (!mCoreSaveStateNamed(instance->core, instance->state, SAVESTATE_SAVEDATA)) return 0;
    ssize_t size = instance->state->size(instance->state);
    return size > 0 ? (size_t)size : 0;
}

bool MGCopyState(MGInstance *instance, uint8_t *output, size_t size)
{
    if (!instance || !mg_copy_file(instance->state, output, size)) return false;
    instance->state->close(instance->state);
    instance->state = NULL;
    return true;
}

bool MGLoadState(MGInstance *instance, const uint8_t *data, size_t size)
{
    if (!instance || !instance->save || !data) return false;
    struct VFile *file = VFileFromConstMemory(data, size);
    if (!file) return false;
    // mCoreLoadStateNamed applies a state's save even when it refuses the console part, and doesn't
    // report a truncated one, so check both parts first.
    struct mCore *core = instance->core;
    struct mStateExtdata extra;
    mStateExtdataInit(&extra);
    void *console = mCoreExtractState(core, file, NULL);
    bool loaded = console && mStateExtdataDeserialize(&extra, file) && core->loadState(core, console);
    mStateExtdataDeinit(&extra);
    if (console) mappedMemoryFree(console, core->stateSize(core));
    if (loaded) loaded = mCoreLoadStateNamed(core, file, SAVESTATE_SAVEDATA);
    file->close(file);
    return loaded;
}
