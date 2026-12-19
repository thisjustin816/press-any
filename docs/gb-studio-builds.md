# GB Studio builds

A GB Studio build rejects a save written by any other build, because the save's signature is a
hash of the project that changes with every build. Press Any can carry a player's old progress
into a new build by matching variables by name, and a build that makes that easy looks like this.

## The ZIP

Ship a ZIP with three files at its root, all from the same build:

- the ROM (`.gb` or `.gbc`)
- `globals.i`, copied from the build output before another build overwrites it
- a first-boot `.sav`, made by booting the ROM with no save until it has written one

Press Any reads `globals.i` from beside the ROM and attaches it to that Build. It needs the file
from both the old and the new build to match variables by name. It doesn't read the `.sav` in the
ZIP yet; the file is there for tools that do, and so the ZIP is complete.

## The boot save

Make the game write a save as soon as it boots, with no progress in it. In the first scene that
runs, check `If Save Data Exists` and, when false, run `Save Data` to slot 0. Gate Continue on a
variable that New Game sets, never on the save existing, and never overwrite a real save at boot.

## What Press Any does

With that in place, importing the new build into a Game that has a save from an older build offers
to migrate it right away. Without a boot save, Press Any waits for the first save the player makes
and migrates then, so the player has to play until the game saves before anything carries over.
Migrating makes a copy and leaves the original save alone. It is part of Press Any Plus; without
Plus the original save keeps working as it is. The new build's own boot save supplies
the position, because scenes and scripts sit at different addresses in each build, so a game that
wants the player put back must keep its place in a variable (see "Keeping the player's place").

## What carries over

Only the variables. A GB Studio save holds more than variables: the engine's records for script
variables, script contexts, input and timer events, music, the current scene, the scene stack,
actors and the random seed. Everything except the variable words comes from the new build's own
first-boot save, byte for byte: the signature, the size field and header, and every runtime record.
That is why the new build accepts the result.

The player therefore resumes wherever the new build starts from its boot state, with the old
story variables in place. Make the title screen route Continue from variables, as Jack & Milo does:
when the story has started, it sends the player to the Toy Shop with all progress kept. Don't rely on
the scene stored in the save, which is the new build's title.

## Keeping the player's place

Press Any can't translate a position between ROMs, so the game does it. A game that stores its scene
and tile in variables named `VAR_CHECKPOINT` (scene number), with any position variables beside it,
gets them carried like any other variable, and its own load code sends the player there. When both
builds name `VAR_CHECKPOINT`, the migration summary says the game should put the player back. When
either lacks it, the summary says the place wasn't kept and the game starts from its restart point
with progress intact. The game should clear its own transient variables on load. Jack & Milo
Christmas Connection does this from build f5c0672; a headless check of a real save from an older build
landed in the Factory Service Hall on both editions.

Resuming the player's exact place without game help isn't built. It would mean translating scene structs, the scene
stack, script contexts (bytecode addresses in the middle of a script), actors and music pointers
between two ROMs. Scenes have no stable identity across builds beyond their order, scripts change
length, and a wrong guess puts the player in an inconsistent state that no check can detect.
A game can get the same result safely by storing a checkpoint variable at each scene change and
routing Continue to it.

## Quick Play from a zip

A zip that holds one ROM and one `.sav` or `.srm` in the same folder offers **Quick Play with Included
Save**, which starts the temporary session from that save. When the folder also holds
`globals.i`, **Quick Play with My Progress** takes the variables of the newest save of the matching
Game in the library, matched by name as in a migration, and writes them over the zip's save as the
first-boot save. It is offered only when a library save can be read through its Build's variable
file and the ROM can't already read it. Nothing in the library changes, and plain Quick Play stays
the first choice. A save in the zip that isn't beside a single ROM is still its own file.

A zip's save that a migration or a Quick Play has used isn't offered for import afterwards: it was the
new Build's first-boot save, so it holds nothing of the player's. Choosing Not Now, or a failed
migration, leaves it in the queue to import as before.

## Which save Play uses

Migrating pins the new Build to the migrated save, so that Build always plays it. When that Build is
also the Game's preferred Build, the migrated save becomes the Game's preferred save too, since Play
launches that Build. When another Build is the preferred one, the Game's preferred save stays as it
was, because that Build can't read the migrated save. Either way the save's row in Game Details says
which Builds it is the preferred save for. To change it, tap a save and choose Set as Preferred
Save, or choose Preferred Save in a Build's menu.

A GB Studio Build is pinned to its save on its first launch, and a Build's pin outranks the Game's
preferred save. So that marking another save as preferred, or importing one as preferred, takes
effect, it also frees the pin of each GB Studio Build in the Game that points at a different save.
The Build then follows the Game's preferred save. The launch check still stops a Build that can't
read that save, and the Build is pinned again once it can play it safely. A pin on a Build that
isn't GB Studio, which only the player sets, is left alone.
