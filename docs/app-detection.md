# App detection

A Game Boy or Game Boy Color game can ask whether it's running in Press Any, show something special
there, and give the on-screen controller its own colors. The game knocks at an address that no console uses and reads the answer. Anywhere else the
same code reads 0xFF and finds nothing. Game Boy Advance games can't ask.

## The exchange

1. Write the five bytes `KNOCK` (`4B 4E 4F 43 4B`) to 0xFF64, one at a time.
2. Read 0xFF64 once for each byte of the answer:

| Read | Value |
|---|---|
| 1 to 9 | `PRESS ANY` in ASCII (`50 52 45 53 53 20 41 4E 59`) |
| 10 | The answer's format, 1 |
| 11 to 13 | The app's version, such as 2, 0, 1 for 2.0.1 |

After the last byte the address reads 0xFF again. So does every read without a complete knock before
it. Reading in the middle of the knock starts it over, and so does a wrong byte, though a `K` counts as
the first byte of a new one. Any write to 0xFF64 while the answer is being read ends it. Other memory can be
read and written in between, and interrupts can stay on.

Compare all nine letters. Don't treat a single byte as proof, and don't require a particular format:
later formats only add bytes after these, and the ones here keep their places and meanings. A version
number above 254 reads as 254.

## Colors for the controller

After it finds the app, a game can write the five bytes `COLOR` (`43 4F 4C 4F 52`) to 0xFF64 and then
six more:

| Write | Value |
|---|---|
| 6 to 8 | Red, green and blue for A and B, each 0 to 255 |
| 9 to 11 | Red, green and blue for the D-pad, START and SELECT |

The on-screen buttons change to those colors, with a glint of light and a tap the player can feel, and
keep them until the game closes. The body and the lettering printed on it stay in the player's Light or
Dark theme, so pick colors that show up on both. The glint is left out with Reduce Motion on, and the
tap follows the Touch Haptics setting.

- A message that's cut short or has a wrong letter changes nothing.
- Sending different colors later changes them again. The glint and the tap come once each time the
  game is opened.
- Press Any remembers the last colors for each ROM, so a game that resumes from a save state, past the
  point where it sends them, still gets them.
- Send them only after finding the app.

## On the web

[Press Any's web player](../WebPlayer/README.md) gives the same answer, with the version of the app
it's built from, and takes the same colors. It has no save states, so it doesn't remember them.

## Where it's safe

0xFF64 has no register on any console. Mooneye's `unused_hwio` tests write to it and expect 0xFF back,
and their published results pass on the Game Boy, Game Boy Pocket, both Super Game Boys, Game Boy Color
and Game Boy Advance.

## When to ask

- Ask at every start and keep the result in work RAM. Don't put it in the save, which a player can move
  to another emulator or a cartridge.
- A save state holds the game's work RAM, so a game loaded from one keeps the result it had when the
  state was made.
- Loading a save state or resetting ends an exchange. A game loaded from a state made between the knock
  and the last read finds nothing until it asks again.
- The game Press Any runs in the background to find its Super Game Boy border gets no answer, so
  a border can't depend on it.

## In C with GBDK-2020

```c
#include <stdint.h>

#define KNOCK_REG (*(volatile uint8_t *)0xFF64)

uint8_t press_any_version[3];

// Returns 1 in Press Any, with its version in press_any_version.
uint8_t is_press_any(void) {
    static const uint8_t knock[] = "KNOCK";
    static const uint8_t name[] = "PRESS ANY";
    uint8_t i;

    for (i = 0; knock[i]; i++) KNOCK_REG = knock[i];
    for (i = 0; name[i]; i++) {
        if (KNOCK_REG != name[i]) return 0;
    }
    i = KNOCK_REG; // The answer's format.
    for (i = 0; i < 3; i++) press_any_version[i] = KNOCK_REG;
    return 1;
}
```

To color the controller, call this once it returns 1:

```c
void color_controller(void) {
    // Green for A and B, and indigo for the D-pad, START and SELECT.
    static const uint8_t message[] = {'C', 'O', 'L', 'O', 'R', 46, 160, 120, 70, 60, 130};
    uint8_t i;

    for (i = 0; i < sizeof(message); i++) KNOCK_REG = message[i];
}
```

## In assembly

[`TestROMs/src/knock`](../TestROMs/src/knock/main.asm) is a complete RGBDS program that shows what it
reads and colors the controller. Its built ROM is `TestROMs/roms/knock.gbc`: in Press Any it ends with `PRESS ANY`, and elsewhere
with `NO ANSWER`.
