# Screen recording

A recording keeps what the game produced, not a rendered video. Exporting turns it into a movie,
the way exporting a print applies a background to the printer's own rows. Later exports can add
the pixel-grid shaders or a button overlay to a recording made today, because the frames and
buttons are already in the file. Memory readouts can come from running the game again from a
chunk's state with the recorded buttons, which matches the original only for a game that reads
nothing the file doesn't keep: the camera, tilt, turning, sunlight, the real-time clock, a link cable or cheats.

## What a recording holds

Every emulated frame, in order, with:

- the picture the core produced, at its own size (160×144 from SameBoy, without any
  Super Game Boy border, and 240×160 from mGBA), after the core's color correction;
- how long the frame lasted in emulated time;
- the buttons it ran with;
- the stereo audio it produced, at the header's sample rate;
- on the first frame of each chunk, the core's state before that frame ran, when one was taken.

Time is emulated time throughout. A pause adds nothing, and frames run at fast-forward or in slow
motion keep their normal length, so an export plays at the game's own speed.

The Build, Save Profile and Game a recording came from are kept with its Capture, not in the file. A
shared recording adds what identifies the game (see Shared recordings).

## File layout

All integers are little-endian.

| Part | Contents |
|---|---|
| Header | `PARC`, a `UInt16` version (1 or 2), a `UInt32` length, then that many bytes of JSON: `sampleRate` |
| Chunk, repeated | `RCHK`, `UInt32` compressed length, `UInt32` raw length, `UInt32` frame count, `UInt64` duration in nanoseconds, `UInt32` width, `UInt32` height, then the zlib-compressed payload |

A chunk's payload is a `UInt32` state length and that many state bytes (zero for none), then each
frame:

| Field | Type |
|---|---|
| Duration in nanoseconds | `UInt64` |
| Buttons: up, down, left, right, A, B, Start, Select from the lowest bit, then in version 2 L and R | `UInt8` in version 1, `UInt16` in version 2 |
| Sample count, then each sample's left and right | `UInt32`, then `Int16` pairs |
| New color count, then each new color as BGRA | `UInt32`, then `UInt32` each |
| Each pixel's color index, XORed with the same pixel's index in the frame before | `UInt16` each |

A Game Boy or Game Boy Color recording is version 1, and a Game Boy Advance one version 2. The
buttons are the only difference between them.

A chunk's colors are numbered in the order they first appear, so its indices stay 16-bit. The
first frame of a chunk is XORed with zeros. Each chunk decodes on its own, so a recording cut short
by a crash keeps every chunk it finished, and a reader stops at the first incomplete one.

A chunk starts on a frame that brings a state, when a frame's size changes, when its colors would
pass 65,536, or after 600 frames.

A reader refuses a chunk header that claims more frames than that, or a payload that inflates to
more than its frames, colors and a 16 MB state could fill or more than zlib could make of its
compressed bytes. It grows the inflated payload only as zlib fills it, so a header that lies
costs no more memory than its payload really holds. Frames are at most 256 pixels a side and
carry at most 16,384 samples.

## Shared recordings

A `.parec` file is a recording with which game it was in front, so another library can watch it or
play on from it.

| Part | Contents |
|---|---|
| Header | `PASR`, a `UInt16` version (1), a `UInt32` length up to 64 KB, then that many bytes of JSON |
| Recording | The whole recording, from its own `PARC` header to its last chunk |

| JSON field | Contents |
|---|---|
| `title` | The Game's title in the sender's library |
| `system` | `gb`, `gbc` or `gba` |
| `imageSHA256` | The hash of the ROM that was running, patches included |
| `core` | The `identifier` and `version` of the core the Build was pinned to; left out when it had none |
| `recordedAt` | When it was recorded, in seconds since the start of 2001 |

Nothing else is needed to play on, because each state already holds the cartridge's save, the hardware
the game ran on and, for Game Boy games, the clock. A Game Boy Advance game's clock is the
phone's own time. The ROM is never in the file, but the save is, so whatever the player typed into the
game goes with it.

Playing on starts from a state, so a point falls on the first frame of a chunk that has one. Running the
recorded buttons from there gives the recorded frames on both cores with the test ROMs
(`testASharedRecordingPlaysOnFromTheMiddleOnEachCore`).

## Recent gameplay

While nothing is recording, the recorder keeps the newest chunks that together cover the recent
length. Starting a recording with them writes those chunks first, so the recording begins at the
oldest kept chunk's first frame, and the chunk still filling carries on into the recording.

The app keeps 10 seconds. It takes a state every 120 frames, after a state loads and after the game
restarts, so a chunk starts at each. A recording started without the recent gameplay opens on the
next frame the game runs, which brings a state the app asks for as the recording starts.

Encoding and writing run on a queue of their own. The frame loop hands each frame over and waits
only when 60 frames are already waiting, which can happen at unlimited fast-forward.

## Carrying on after the app ends

Going to the background closes the chunk being filled, so the file holds every frame so far, and
asks for a state, so the next chunk starts on one. A recording carried on after iOS ended the app
reopens its file for appending: anything after the last whole chunk is cut off, the header isn't
written again, the recorded time counts on from the chunks' durations, and frames are left out
until one brings a state. The file stays one recording with one header.

## Size and cost

Measured on 60 seconds of Jack & Milo Christmas Connection with a release build on Linux:

| Track | Bytes per second |
|---|---|
| Video | about 5,300 |
| States every 120 frames | about 21,700 |
| Audio | about 120,000 |
| All together | about 147,000, so about 9 MB a minute |

Encoding took 2.7 ms a frame and decoding 1.2 ms a frame on that machine. Audio is nearly all of the
size; storing each sample as a change from the one before saved nothing, because SameBoy's high-pass
filter keeps the level moving.

Game Boy Advance recordings were measured on 30 seconds each, also with a release build on Linux and
states of about 430 KB: the project's own button-test ROM took about 52,000 bytes per second, and a scrolling
picture of random colors with that ROM's sound, more detailed than most games, about 257,000, or
15 MB a minute. Encoding took 2.5 and 3.8 ms a frame, and taking a state 0.5 ms.
