# Regenerate Chunk Tool

Select chunks for regeneration with a native conditions panel and a toolbar
shortcut. This is a chunk-reset tool, not a copy of Broom's cleanup behavior.

## Usage

1. Enable the mod, then select **Regenerate Chunk Tool** in the shortcut bar
   (or the controller Quick panel's Tools pages).
2. Choose which natural features to include: **Enemies**, **Trees and plants**,
   **Rocks**, **Cliffs**, **Resources and fluids**, **Decoratives**, and
   **Other natural entities**. All default to enabled.
3. Press the green circular-arrow tool button if needed, and drag an area on the surface you are viewing.
   Any overlapping 32x32 chunks are selected; exact right/bottom boundaries do
   not include the next chunk. Only already-generated chunks are eligible.
4. Review the counts and press **Confirm regeneration**, or Cancel.
   **Confirm action** defaults on. Turning it off starts regeneration immediately
   after selection, without the review pane. All other safeguards still apply.

The **Reset options** button at the bottom restores all natural-generation
checkboxes, player-structure protection and confirmation to enabled, and turns
both preservation options and resource refill off. It cancels a pending selection but does not regenerate
anything or change an operation already in progress.

## Reset modes and safety

**Full reset** deletes eligible chunks, then generates them again using the
surface's existing seed, current mods and generation settings. Unchecked natural
categories are removed after generation. Terrain changes, paving, pollution
and entities in a deleted chunk are lost. This is not an earlier-save rollback,
and current evolution/time/mod behavior can affect generated entities.

- Back up your save. There is **no Undo**.
- Chunks with players or characters are always skipped, including physical
  characters while the player uses remote view.
- **Protect chunks with player structures** defaults on. Unchecking it allows
  destructive resets; it does not disable player protection. With Confirm action
  off, selection itself starts the destructive operation.
- Multiplayer requires administrator rights and area-selection permission.
- Space platforms are unsupported.
- The selection limit is **5,120 chunks**. Work runs in batches of four to avoid
  one huge synchronous regeneration call. Protection is rechecked before each
  chunk is changed.

**Preserve player entities** regenerates natural entities in place,
without deleting chunks or rebuilding your factory. Buildings, inventories,
wiring and existing terrain stay intact. Natural generation respects collisions.
Enabled existing cliffs remain; this mode cannot rebuild missing cliffs.
Disabled categories are removed. It is deliberately not a full terrain reset.

When **Resources and fluids** is checked, existing deposits beneath preserved
player entities or preserved player tiles keep their remaining amounts instead
of being erased. This includes ore under mining drills, oil under pumpjacks,
and deposits under paving with no building above them.
Uncovered deposits still regenerate normally. Unchecking **Resources and
fluids** removes deposits even beneath preserved buildings.

**Preserve player tiles** defaults off. When enabled, full resets restore
player-placeable tiles such as paving, landfill, foundation and artificial
soils, including their hidden/double-hidden layers. Natural entity collision
footprints and decorative placements are excluded from these tiles even when
their generation categories are enabled. This also applies in entity-preservation
mode. Existing resource deposits are the exception: they remain when
**Resources and fluids** is checked. Newly generated resources on paving where
no deposit existed before are removed. Other terrain still follows the selected
reset mode.

**Refill preserved and exhausted resources** defaults off and appears when either preservation
option is enabled. It also requires **Resources and fluids**. It raises existing
preserved ore to at least the fresh generator richness at its tile coordinates,
and infinite resources such as oil to at least their stored initial amounts.
Richer deposits are never reduced. Missing or fully mined deposits beneath
preserved buildings or player tiles are also recreated where the current native
generator places them. This includes recovering ore removed by an earlier reset.
Other natural entities and decoratives remain excluded from preserved tiles.

Finite refill uses the current surface seed and generation settings, not a
historical save. If a resource has no valid fresh richness, it remains intact
and the operation reports a failure rather than guessing an amount. No
temporary reference surfaces are used when refill is off. With refill on, a
temporary native-generated surface identifies missing resource placements using
the same generation settings and surface properties. It is hidden from the native
surface list, its chunks are cleared in batches, and it is deleted before the
operation reports completion. Do not uninstall the mod while an operation is
running. If a player or character enters the temporary surface through another
mod or a script, cleanup is refused and explicitly reported rather than deleting
the character.

Factorio does not expose who placed an existing tile. Detection uses
player-placeable tile prototypes and their hidden layers, so unusual mods that
naturally generate the same tile types will also have those tiles preserved.
Tile snapshots are taken just before each eligible chunk is changed.

Both preservation options require **Protect chunks with player structures**.
They appear indented beneath the protection checkbox.
Unchecking protection clears and hides them; rechecking shows them but leaves
them unchecked. Protection itself remains usable in preservation mode.

With both preservation options unchecked and protection still enabled, chunks
containing player structures are skipped entirely. Unchecking protection instead
allows those chunks to be reset, destroying the structures and their contents.

The invoking player's force chart is refreshed after each completed chunk, so
the minimap and remote map do not need a proximity update. Selected previously
uncharted chunks become charted.

Exclusions apply only to this operation. They do not change the surface's global
generation settings or prevent later enemy expansion, migration or scripted
spawns. Native generated nests and their spawned creatures are filtered as
generation occurs, including creatures spawned across chunk boundaries.
Unrelated neighboring nests are not suppressed. Other mods' generation
callbacks may also affect results.

## Local installation

Requires Factorio **2.1**. Space Age is optional and adds its planet-specific
natural prototypes. Install the release ZIP in `%APPDATA%\Factorio\mods`, or copy
this folder there as `regenerate-chunk-tool`, excluding tests, ZIPs and `.git`.
Do not install both the folder and ZIP.

The source and issue tracker are on
[GitHub](https://github.com/wrenh/regenerate-chunk-tool).
Factorio Mod Portal publication is on hold until requested.

## Tests

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\tests\run.ps1 `
  -FactorioPath 'D:\SteamLibrary\steamapps\common\Factorio\bin\x64\factorio.exe'
```

Add `-SpaceAge` for planet-specific tests. Tests use isolated configuration,
mods and save data, without changing your active game or saves.

## Packaging

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\package.ps1
```

Creates matching ZIPs here and in `%APPDATA%\Factorio\mods`, without editing the
active mod list. Restart Factorio and enable the mod when ready.

## License

Original code and documentation are MIT licensed; see [LICENSE](LICENSE).
The green circular-arrow tool icon was created for this mod.
