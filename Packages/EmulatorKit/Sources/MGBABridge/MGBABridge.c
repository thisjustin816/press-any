#include "MGBABridge.h"

#include <mgba-util/audio-buffer.h>
#include <mgba-util/audio-resampler.h>
#include <mgba-util/memory.h>
#include <mgba-util/vfs.h>
#include <mgba/core/cheats.h>
#include <mgba/core/core.h>
#include <mgba/core/log.h>
#include <mgba/core/serialize.h>
#include <mgba/core/timing.h>
#include <mgba/core/version.h>
#include <mgba/gba/core.h>
#include <mgba/internal/gba/cheats.h>
#include <mgba/internal/gba/gba.h>
#include <mgba/internal/gba/input.h>
#include <mgba/internal/gba/sio/lockstep.h>

#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <string.h>

#define MG_WIDTH 240u
#define MG_HEIGHT 160u
#define MG_SAMPLE_RATE 48000u
#define MG_AUDIO_CAPACITY 32768u
#define MG_MAXIMUM_ROM_SIZE 0x02000000u

// mGBA takes a sensor's value shifted left. A cartridge's 12-bit tilt reading moves about 224 a g
// (https://problemkaputt.de/gbatek-gba-cart-tilt-sensor.htm).
#define MG_TILT_PER_G (224.0 * (1 << 22))
// The turn sensor's sensitivity isn't documented. This moves its reading 52 a radian a second, in
// the range mGBA's own handheld versions use.
#define MG_TURN_PER_RADIAN (52.0 * (1 << 21))

// What a light sensor reads in the dark, by the calibration mGBA's levels start from.
#define MG_DARK_READING 0xe9

// mGBA's build generates these. The core only links against them.
const char *const binaryName = "mgba";
const char *const projectName = "mGBA";
const char *const projectVersion = "0.11.0";

// The cable between two consoles.
struct MGCable {
    struct GBASIOLockstepCoordinator coordinator;
    struct mLockstepUser user;
    struct MGPlug {
        // First, so the driver's callbacks can recover the plug.
        struct GBASIOLockstepDriver driver;
        MGInstance *instance;
        /// How far the console has run since the cable went in.
        uint64_t cycles;
        void (*set_mode)(struct GBASIODriver *driver, enum GBASIOMode mode);
    } plugs[MG_LINKED_CONSOLES];
};

struct MGInstance {
    // First, so mGBA's stream callbacks can recover the instance.
    struct mAVStream stream;
    struct mCore *core;
    struct {
        struct mRotationSource source;
        int32_t tilt_x, tilt_y, turn;
    } motion;
    struct {
        struct GBALuminanceSource source;
        uint8_t reading;
    } light;
    struct {
        struct mRumbleIntegrator integrator;
        double level;
    } rumble;
    /// Owned by the core. Holds the save, and after it a cartridge clock's registers.
    struct VFile *save;
    struct VFile *state;
    struct mAudioBuffer output;
    struct mAudioResampler resampler;
    uint64_t nanosecond_remainder;
    mColor pixels[MG_WIDTH * MG_HEIGHT];
    uint32_t display_pixels[MG_WIDTH * MG_HEIGHT];
    uint32_t *color_table;
    struct MGCable *cable;
    /// A loaded state holds no picture, so `pixels` is from before it until a frame runs.
    bool is_picture_old;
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

static int32_t mg_read_tilt_x(struct mRotationSource *source)
{
    return ((MGInstance *)((char *)source - offsetof(MGInstance, motion.source)))->motion.tilt_x;
}

static int32_t mg_read_tilt_y(struct mRotationSource *source)
{
    return ((MGInstance *)((char *)source - offsetof(MGInstance, motion.source)))->motion.tilt_y;
}

static int32_t mg_read_turn(struct mRotationSource *source)
{
    return ((MGInstance *)((char *)source - offsetof(MGInstance, motion.source)))->motion.turn;
}

// Each reading uses the light at that moment, so there is nothing to take ahead of it.
static void mg_sample_light(struct GBALuminanceSource *source)
{
    (void)source;
}

static uint8_t mg_read_light(struct GBALuminanceSource *source)
{
    return ((MGInstance *)((char *)source - offsetof(MGInstance, light.source)))->light.reading;
}

static void mg_set_rumble(struct mRumbleIntegrator *integrator, float level)
{
    ((MGInstance *)((char *)integrator - offsetof(MGInstance, rumble.integrator)))->rumble.level = level;
}

static struct GBACartridgeHardware *mg_hardware(MGInstance *instance)
{
    return &((struct GBA *)instance->core->board)->memory.hw;
}

// The motor's switch is part of a state, but how long it has been on isn't.
static void mg_restart_rumble(MGInstance *instance)
{
    struct GBA *gba = instance->core->board;
    mRumbleIntegratorReset(&instance->rumble.integrator);
    instance->rumble.integrator.state = (gba->memory.hw.devices & HW_RUMBLE) && (gba->memory.hw.pinState & 8);
    instance->rumble.level = 0;
    gba->lastRumble = mTimingCurrentTime(&gba->timing);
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

    instance->motion.source.readTiltX = mg_read_tilt_x;
    instance->motion.source.readTiltY = mg_read_tilt_y;
    instance->motion.source.readGyroZ = mg_read_turn;
    core->setPeripheral(core, mPERIPH_ROTATION, &instance->motion.source);
    instance->light.source.sample = mg_sample_light;
    instance->light.source.readLuminance = mg_read_light;
    core->setPeripheral(core, mPERIPH_GBA_LUMINANCE, &instance->light.source);
    MGSetSunlight(instance, 0);
    mRumbleIntegratorInit(&instance->rumble.integrator);
    instance->rumble.integrator.setRumble = mg_set_rumble;
    core->setPeripheral(core, mPERIPH_RUMBLE, &instance->rumble.integrator.d);
    return instance;
}

void MGDestroy(MGInstance *instance)
{
    if (!instance) return;
    MGUnplugCable(instance);
    if (instance->state) instance->state->close(instance->state);
    mAudioResamplerDeinit(&instance->resampler);
    mAudioBufferDeinit(&instance->output);
    mCoreConfigDeinit(&instance->core->config);
    // Closes the image and the save too.
    instance->core->deinit(instance->core);
    free(instance->color_table);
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

// The core draws red in the low byte and leaves the high one unused. It widens each channel from the
// console's five bits.
static void mg_color_picture(MGInstance *instance)
{
    const uint32_t *table = instance->color_table;
    for (size_t i = 0; i < MG_WIDTH * MG_HEIGHT; i++) {
        uint32_t pixel = instance->pixels[i];
        instance->display_pixels[i] = table
            ? table[(pixel >> 3 & 0x1fu) | (pixel >> 6 & 0x3e0u) | (pixel >> 9 & 0x7c00u)]
            : 0xff000000u | ((pixel & 0xffu) << 16) | (pixel & 0xff00u) | ((pixel >> 16) & 0xffu);
    }
}

static uint32_t mg_run_slice(struct mCore *core, void (*run)(struct mCore *))
{
    uint32_t start = (uint32_t)mTimingCurrentTime(core->timing);
    run(core);
    // The clock wraps, and a minimal core keeps no wider one.
    return (uint32_t)mTimingCurrentTime(core->timing) - start;
}

static MGFrameView mg_frame(MGInstance *instance, uint32_t cycles)
{
    mg_resample_audio(instance);
    uint64_t scaled = cycles * 1000000000ull + instance->nanosecond_remainder;
    instance->nanosecond_remainder = scaled % GBA_ARM7TDMI_FREQUENCY;
    return (MGFrameView){
        .width = MG_WIDTH,
        .height = MG_HEIGHT,
        .pixels = instance->display_pixels,
        .emulated_nanoseconds = scaled / GBA_ARM7TDMI_FREQUENCY,
    };
}

MGFrameView MGRunFrame(MGInstance *instance)
{
    if (!instance || !instance->save || instance->cable) return (MGFrameView){0};
    uint32_t cycles = mg_run_slice(instance->core, instance->core->runFrame);
    instance->is_picture_old = false;
    mg_color_picture(instance);
    return mg_frame(instance, cycles);
}

static struct GBASIOLockstepPlayer *mg_player(struct MGPlug *plug)
{
    return TableLookup(&plug->driver.coordinator->players, plug->driver.lockstepId);
}

// Both consoles run on the caller's thread, which reads who waits for whom from the players.
static void mg_ignore_wait(struct mLockstepUser *user)
{
    (void)user;
}

// A console that isn't the clock's owner queues each mode change for the owner, which takes them only
// when it next runs. mGBA's queue holds eight and overflows into a null pointer, so a change replaces
// the last one still waiting.
static void mg_set_mode(struct GBASIODriver *driver, enum GBASIOMode mode)
{
    struct MGPlug *plug = (struct MGPlug *)driver;
    struct GBASIOLockstepCoordinator *coordinator = plug->driver.coordinator;
    int id = mg_player(plug)->playerId;
    for (int i = 0; i < coordinator->nAttached && id != 0; i++) {
        struct GBASIOLockstepPlayer *other = TableLookup(&coordinator->players, coordinator->attachedPlayers[i]);
        for (struct GBASIOLockstepEvent **next = &other->queue; *next;) {
            struct GBASIOLockstepEvent *event = *next;
            if (event->type != SIO_EV_MODE_SET || event->playerId != id) {
                next = &event->next;
                continue;
            }
            *next = event->next;
            event->next = other->freeList;
            other->freeList = event;
        }
    }
    plug->set_mode(driver, mode);
}

bool MGPlugCable(MGInstance *first, MGInstance *second)
{
    if (!first || !second || first == second || !first->save || !second->save) return false;
    if (first->cable || second->cable) return false;
    // A picture that a state left old can't be drawn once the cable is in.
    MGFrameView picture;
    if (!MGRefreshFrame(first, &picture) || !MGRefreshFrame(second, &picture)) return false;
    struct MGCable *cable = calloc(1, sizeof(*cable));
    if (!cable) return false;
    GBASIOLockstepCoordinatorInit(&cable->coordinator);
    cable->user.sleep = mg_ignore_wait;
    cable->user.wake = mg_ignore_wait;
    // The clock's owner is the first one attached.
    MGInstance *instances[MG_LINKED_CONSOLES] = {first, second};
    for (int i = 0; i < MG_LINKED_CONSOLES; i++) {
        struct MGPlug *plug = &cable->plugs[i];
        plug->instance = instances[i];
        GBASIOLockstepDriverCreate(&plug->driver, &cable->user);
        plug->set_mode = plug->driver.d.setMode;
        plug->driver.d.setMode = mg_set_mode;
        GBASIOLockstepCoordinatorAttach(&cable->coordinator, &plug->driver);
        plug->instance->cable = cable;
        plug->instance->core->setPeripheral(plug->instance->core, mPERIPH_GBA_LINK_PORT, &plug->driver.d);
    }
    // mGBA tells the owner a console's mode when it changes. A game that already waits in its link mode
    // would never be seen, so its mode changes and comes back.
    struct GBASIODriver *driver = &cable->plugs[1].driver.d;
    enum GBASIOMode mode = driver->p->mode;
    cable->plugs[1].set_mode(driver, (enum GBASIOMode)-1);
    cable->plugs[1].set_mode(driver, mode);
    return true;
}

void MGUnplugCable(MGInstance *instance)
{
    if (!instance || !instance->cable) return;
    struct MGCable *cable = instance->cable;
    for (int i = MG_LINKED_CONSOLES - 1; i >= 0; i--) {
        MGInstance *linked = cable->plugs[i].instance;
        linked->core->setPeripheral(linked->core, mPERIPH_GBA_LINK_PORT, NULL);
        linked->cable = NULL;
    }
    GBASIOLockstepCoordinatorDeinit(&cable->coordinator);
    free(cable);
}

bool MGHasCable(MGInstance *instance)
{
    return instance && instance->cable;
}

bool MGRunLinkedFrames(MGInstance *first, MGFrameView frames[MG_LINKED_CONSOLES])
{
    if (!first || !first->cable || first->cable->plugs[0].instance != first || !frames) return false;
    struct MGPlug *plugs = first->cable->plugs;
    uint32_t cycles[MG_LINKED_CONSOLES] = {0};
    for (bool finished = false; !finished;) {
        // The console that is behind runs, unless it waits for the other.
        struct MGPlug *next = NULL;
        for (int i = 0; i < MG_LINKED_CONSOLES; i++) {
            if (!mg_player(&plugs[i])->asleep && (!next || plugs[i].cycles < next->cycles)) next = &plugs[i];
        }
        if (!next) return false;
        struct mCore *core = next->instance->core;
        uint32_t frame = core->frameCounter(core);
        uint32_t ran = mg_run_slice(core, core->runLoop);
        next->cycles += ran;
        cycles[next - plugs] += ran;
        if (core->frameCounter(core) == frame) continue;
        // The other console may run on into the picture after this one.
        next->instance->is_picture_old = false;
        mg_color_picture(next->instance);
        finished = next == &plugs[0];
    }
    for (int i = 0; i < MG_LINKED_CONSOLES; i++) frames[i] = mg_frame(plugs[i].instance, cycles[i]);
    return true;
}

bool MGSetColorTable(MGInstance *instance, const uint32_t *table)
{
    if (!instance) return false;
    if (!table) {
        free(instance->color_table);
        instance->color_table = NULL;
        return true;
    }
    size_t size = MG_RGB555_COLORS * sizeof(*table);
    if (!instance->color_table) instance->color_table = malloc(size);
    if (!instance->color_table) return false;
    memcpy(instance->color_table, table, size);
    return true;
}

// Runs a frame for its picture and undoes the rest of it.
static bool mg_draw_loaded_state(MGInstance *instance)
{
    size_t size = MGMakeState(instance);
    uint8_t *state = size ? malloc(size) : NULL;
    if (!state || !MGCopyState(instance, state, size)) {
        free(state);
        return false;
    }
    instance->core->runFrame(instance->core);
    bool restored = MGLoadState(instance, state, size);
    free(state);
    // Loading makes a few samples of its own, so this comes after it.
    mAudioBufferClear(instance->core->getAudioBuffer(instance->core));
    instance->is_picture_old = false;
    return restored;
}

bool MGRefreshFrame(MGInstance *instance, MGFrameView *frame)
{
    if (!instance || !instance->save || !frame) return false;
    if (instance->is_picture_old && !mg_draw_loaded_state(instance)) return false;
    mg_color_picture(instance);
    *frame = (MGFrameView){.width = MG_WIDTH, .height = MG_HEIGHT, .pixels = instance->display_pixels};
    return true;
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
    mg_restart_rumble(instance);
}

bool MGHasTiltSensor(MGInstance *instance)
{
    return instance && instance->save && (mg_hardware(instance)->devices & HW_TILT);
}

bool MGHasTurnSensor(MGInstance *instance)
{
    return instance && instance->save && (mg_hardware(instance)->devices & HW_GYRO);
}

bool MGHasLightSensor(MGInstance *instance)
{
    return instance && instance->save && (mg_hardware(instance)->devices & HW_LIGHT_SENSOR);
}

static int32_t mg_sensor_value(double value)
{
    if (isnan(value)) return 0;
    return (int32_t)fmax(INT32_MIN, fmin(INT32_MAX, value));
}

void MGSetTilt(MGInstance *instance, double x, double y)
{
    if (!instance) return;
    instance->motion.tilt_x = mg_sensor_value(x * MG_TILT_PER_G);
    instance->motion.tilt_y = mg_sensor_value(y * MG_TILT_PER_G);
}

void MGSetTurn(MGInstance *instance, double rate)
{
    if (instance) instance->motion.turn = mg_sensor_value(rate * MG_TURN_PER_RADIAN);
}

void MGSetSunlight(MGInstance *instance, unsigned level)
{
    if (!instance) return;
    if (level > MG_SUNLIGHT_LEVELS) level = MG_SUNLIGHT_LEVELS;
    // A cartridge reads lower in more light.
    instance->light.reading = (uint8_t)(MG_DARK_READING - (level ? GBA_LUX_LEVELS[level - 1] : 0));
}

double MGConsumeRumble(MGInstance *instance)
{
    if (!instance) return 0;
    double level = instance->rumble.level;
    instance->rumble.level = 0;
    return level;
}

static size_t mg_hex_digits(const char *text)
{
    return strspn(text, "0123456789ABCDEFabcdef");
}

// The number of value digits in "XXXXXXXX YYYYYYYY", "XXXXXXXX YYYY" or "XXXXXXXX:YY", or zero for
// anything else. mGBA's own reader takes some lines with text left over.
static size_t mg_code_length(const char *code, bool *is_address)
{
    if (!code || mg_hex_digits(code) < 8) return 0;
    code += 8;
    *is_address = *code == ':';
    if (*is_address) code++;
    else code += strspn(code, " ");
    size_t digits = mg_hex_digits(code);
    if (code[digits]) return 0;
    if (*is_address) return digits == 2 || digits == 4 || digits == 8 ? digits : 0;
    return digits == 4 || digits == 8 ? digits : 0;
}

// Reads a cheat into a set of its own. NULL stores the index of the code that failed.
static struct mCheatSet *mg_read_cheat(struct mCheatDevice *device, MGCheat cheat, size_t *failed)
{
    *failed = 0;
    if (!cheat.codes || cheat.count == 0) return NULL;
    struct mCheatSet *set = device->createSet(device, NULL);
    struct GBACheatSet *gba_set = (struct GBACheatSet *)set;
    size_t last_length = 0;
    bool last_is_address = false;
    for (size_t i = 0; i < cheat.count; i++) {
        *failed = i;
        bool is_address = false;
        size_t length = mg_code_length(cheat.codes[i], &is_address);
        if (length == 0) goto unreadable;
        // The rest of a longer code comes in the same format. mGBA keeps a pointer into a list that
        // another format's code could move.
        bool is_partial = gba_set->incompletePatch || gba_set->incompleteCheat != COMPLETE;
        if (is_partial && (is_address || last_is_address || length != last_length)) goto unreadable;
        size_t known = mCheatListSize(&set->list);
        if (!mCheatAddLine(set, cheat.codes[i], GBA_CHEAT_AUTODETECT)) goto unreadable;
        // These wait for a button on the cheat device itself.
        for (; known < mCheatListSize(&set->list); known++) {
            if (mCheatListGetPointer(&set->list, known)->type == CHEAT_IF_BUTTON) goto unreadable;
        }
        last_length = length;
        last_is_address = is_address;
    }
    if (gba_set->incompletePatch || gba_set->incompleteCheat != COMPLETE) goto unreadable;
    // A condition with no end covers the rest of the cheat. mGBA would ignore the condition.
    if (gba_set->currentBlock != COMPLETE) {
        struct mCheat *block = mCheatListGetPointer(&set->list, gba_set->currentBlock);
        uint32_t covered = (uint32_t)(mCheatListSize(&set->list) - gba_set->currentBlock - 1);
        if (block->repeat) block->negativeRepeat = covered - block->repeat;
        else block->repeat = covered;
        gba_set->currentBlock = COMPLETE;
    }
    return set;

unreadable:
    mCheatSetDeinit(set);
    return NULL;
}

size_t MGCheckCheat(MGCheat cheat)
{
    pthread_once(&mg_once, mg_set_up);
    struct mCheatDevice *device = GBACheatDeviceCreate();
    size_t failed = 0;
    struct mCheatSet *set = mg_read_cheat(device, cheat, &failed);
    if (set) mCheatSetDeinit(set);
    mCheatDeviceDestroy(device);
    return set ? cheat.count : failed;
}

// Two hooks at one address would each save the other's breakpoint as the game's instruction.
static void mg_share_hook(struct mCheatDevice *device, struct GBACheatSet *set)
{
    if (!set->hook) return;
    for (size_t i = 0; i < mCheatSetsSize(&device->cheats); i++) {
        struct GBACheatSet *other = (struct GBACheatSet *)*mCheatSetsGetPointer(&device->cheats, i);
        if (!other->hook || other->hook->address != set->hook->address) continue;
        free(set->hook);
        set->hook = other->hook;
        set->hook->refs++;
        return;
    }
}

bool MGSetCheats(MGInstance *instance, const MGCheat *cheats, size_t count)
{
    if (!instance || !instance->save || (count && !cheats)) return false;
    for (size_t i = 0; i < count; i++) {
        if (cheats[i].count == 0 || MGCheckCheat(cheats[i]) != cheats[i].count) return false;
    }
    struct mCheatDevice *device = instance->core->cheatDevice(instance->core);
    while (mCheatSetsSize(&device->cheats)) {
        struct mCheatSet *set = *mCheatSetsGetPointer(&device->cheats, mCheatSetsSize(&device->cheats) - 1);
        // Turning a cheat off is what puts the ROM bytes it changed back.
        set->enabled = false;
        mCheatRefresh(device, set);
        mCheatRemoveSet(device, set);
        mCheatSetDeinit(set);
    }
    for (size_t i = 0; i < count; i++) {
        size_t failed;
        struct mCheatSet *set = mg_read_cheat(device, cheats[i], &failed);
        if (!set) continue;
        mg_share_hook(device, (struct GBACheatSet *)set);
        mCheatAddSet(device, set);
    }
    return true;
}

uint8_t MGReadMemory(MGInstance *instance, uint32_t address)
{
    return instance && instance->save ? (uint8_t)instance->core->rawRead8(instance->core, address, -1) : 0;
}

size_t MGMakeState(MGInstance *instance)
{
    if (!instance || !instance->save || instance->cable) return 0;
    if (instance->state) instance->state->close(instance->state);
    instance->state = VFileMemChunk(NULL, 0);
    if (!instance->state) return 0;
    if (!mCoreSaveStateNamed(instance->core, instance->state, SAVESTATE_SAVEDATA)) return 0;
    ssize_t size = instance->state->size(instance->state);
    if (size == (ssize_t)instance->core->stateSize(instance->core)) {
        // mGBA ends the list of parts after the console's with an empty entry, but leaves the whole
        // list out when a game has no save, and MGLoadState takes that for a truncated state.
        static const uint8_t end[16];
        if (instance->state->seek(instance->state, 0, SEEK_END) != size) return 0;
        if (instance->state->write(instance->state, end, sizeof(end)) != sizeof(end)) return 0;
        size += sizeof(end);
    }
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
    if (!instance || !instance->save || instance->cable || !data) return false;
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
    if (loaded) {
        mg_restart_rumble(instance);
        instance->is_picture_old = true;
    }
    file->close(file);
    return loaded;
}
