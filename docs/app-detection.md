# App detection

A Game Boy or Game Boy Color game can ask whether it's running in Press Any, and show something special
there. The game knocks at an address that no console uses and reads the answer. Anywhere else the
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

## In assembly

[`TestROMs/src/knock`](../TestROMs/src/knock/main.asm) is a complete RGBDS program that shows what it
reads. Its built ROM is `TestROMs/roms/knock.gbc`: in Press Any it ends with `PRESS ANY`, and elsewhere
with `NO ANSWER`.
