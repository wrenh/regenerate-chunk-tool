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

The pane has no permanent warning or selection-help text at the bottom. Action
feedback clears 10 seconds of game time after its last update, including while
the pane is closed. Reopening it does not extend the timer. Confirmation details
remain until handled, and chat notifications are unchanged. The tool button's
tooltip retains the selection limit and backup reminder.

If confirmation is disabled, the review pane shows a prominent reason and
guidance above the button, with the same reason in its tooltip. When every chunk
is skipped for player-created entities, it explains how to switch from whole-chunk
skipping to tile skipping and reselect the area without destroying your structures.

**Preserve biter creep** follows Enemies without indentation and defaults on. Checked,
it keeps only the native biter/worm decals and nest-area mushroom, lichen,
plant and stump decorations that existed before the operation;
it does not add new creep. Unchecked, it removes those decals from the selected
chunks. It is independent of **Enemies**, **Decoratives** and structure protection,
and takes precedence over decorative/player-tile exclusion for existing creep.
Other decoratives continue to follow their normal options.

The two skip modes are mutually exclusive. **Skip tiles with player-created
entities** is selected by default; **Skip chunks with player-created entities**
is not. All other options start checked, including resource refill. **Reset
options** restores these defaults without regenerating anything or changing a
running operation. It cancels a pending selection.

**Preserve nuclear scorch marks** defaults on and covers native large
scorch-mark entities, nuclear ground decals and scorched terrain, independently
of **Other natural entities** and **Decoratives**. Checked, it keeps the original
residue without adding new marks. Unchecked, it clears the residue and restores
natural terrain where safe. It never replaces player paving or creates water
under a preserved building. Native scorch marks retain their fade setting;
recreating one after a full reset restarts its native fade timer.
Unsafe scorch-ground removal is reported as a failed chunk instead of guessing
terrain or putting water under a preserved building.

## Reset modes and safety

**Full reset** deletes eligible chunks, then generates them again using the
surface's existing seed, current mods and generation settings. Unchecked natural
categories are removed after generation. Terrain changes, paving, pollution
and entities in a deleted chunk are lost. This is not an earlier-save rollback,
and current evolution/time/mod behavior can affect generated entities.

- Back up your save. There is **no Undo**.
- Chunks with players or characters are always skipped, including physical
  characters while the player uses remote view.
- Progress and completion report the full selected chunk count, total skipped
  chunks, and how many were skipped because of players or characters. This includes
  skips shown in the preview as well as chunks protected after confirmation.
- **Skip chunks with player-created entities** skips whole chunks containing
  structures. **Skip tiles with player-created entities** instead regenerates
  natural features around preserved content. Unchecking both allows destructive
  full resets; player protection remains on. With Confirm action off, selection
  itself starts the destructive operation.
- Multiplayer requires administrator rights and area-selection permission.
- Space platforms are unsupported.
- The selection limit is **12,288 chunks**. Work runs in batches of four to avoid
  one huge synchronous regeneration call. Protection is rechecked before each
  chunk is changed.

**Skip tiles with player-created entities** defaults on and regenerates natural entities in place,
without deleting chunks or rebuilding your factory. Buildings, inventories,
wiring and existing terrain stay intact. Natural generation respects collisions.
Rock/tree footprints and hard decorative footprints are cleared where native
building placement would remove them, including on rails. Soft grass marked as
growing through rail paths is allowed to remain. Preserved creep, nuclear residue
and resources still follow their own checkbox rules.
Enabled cliffs can be restored where the current native generator places them,
but never over buildings or other colliding entities. Resources may share cliff
terrain. Preserved player tiles are excluded. Existing cliff end caps are corrected
in isolation before applying the plan; affected neighboring cliff pieces may be
repaired just outside the selection. If the existing network differs from the
generator, or a required repair would collide with protected content, cliff
restoration for that chunk is skipped and reported without overwriting it.
Disabled categories are removed with native cliff end-cap correction.
It combines the former **Preserve player entities** and **Preserve player tiles**
options and deliberately is not a full terrain reset. The label describes
skipping protected content, not a tile-by-tile terrain reset.

When **Resources and fluids** is checked and refill is unchecked, existing deposits
beneath preserved player entities or preserved player tiles keep their remaining
amounts instead of being erased. This includes ore under mining drills, oil under pumpjacks,
and deposits under paving with no building above them.
Uncovered deposits still regenerate normally. Unchecking **Resources and
fluids** removes deposits even beneath preserved buildings.

Preserved mining drills refresh their native mining/output connections after
regeneration so replaced resources do not leave them stuck. Drills and their
output belts are not rebuilt, and genuinely full output destinations remain full.

Landfill and foundation do not expose deposits that native water generation
occluded. Those deposits are excluded from resource regeneration, preservation
and refill, even beneath a building. Building and player-tile preservation still
apply normally. Deposits that the native generator legitimately places on water
remain eligible.

The same tile-skipping mode keeps player-placeable tiles such as paving,
landfill, foundation and artificial soils, including their hidden/double-hidden
layers. Natural entity collision
footprints and decorative placements are excluded from these tiles even when
their generation categories are enabled. This also applies in entity-preservation
mode. Existing resource deposits are the exception: they remain when
**Resources and fluids** is checked. Newly generated resources on paving where
no deposit existed before are removed. Other terrain still follows the selected
reset mode.

**Refill preserved and exhausted resources** defaults on and appears in
tile-skipping mode. It also requires **Resources and fluids**. It raises existing
preserved ore to at least the fresh generator richness at its tile coordinates,
and infinite resources such as oil to at least their stored initial amounts.
Richer deposits are never reduced. Missing or fully mined deposits beneath
preserved buildings or player tiles are also recreated where the current native
generator places them. This includes recovering ore removed by an earlier reset.
Other natural entities and decoratives remain excluded from preserved tiles.

Finite refill uses the current surface seed and generation settings, not a
historical save. If a resource has no valid fresh richness, it remains intact
and the operation reports a failure rather than guessing an amount. No
temporary reference surfaces are used when refill and cliff restoration are off
and no preserved landfill or foundation requires resource-occlusion checks or
scorched terrain needs clearing. A
temporary native-generated surface identifies missing resource placements using
the same generation settings and surface properties. It is hidden from the native
surface list, its chunks are cleared in batches, and it is deleted before the
operation reports completion. The same reference checks native water occlusion
under landfill and foundation even when refill is off. Cliff restoration also uses this native reference
and a separate hidden workspace to calculate and filter correct cliff end caps;
both are cleared in batches and removed before completion.
Do not uninstall the mod while an operation is
running. If a player or character enters the temporary surface through another
mod or a script, cleanup is refused and explicitly reported rather than deleting
the character.

Factorio does not expose who placed an existing tile. Detection uses
player-placeable tile prototypes and their hidden layers, so unusual mods that
naturally generate the same tile types will also have those tiles preserved.
Tile snapshots are taken just before each eligible chunk is changed.

The skip modes are equally aligned in the pane. Checking one disables the other;
uncheck the active mode before switching. Leaving both unchecked selects full reset.
Refill is hidden and cleared outside
tile-skipping mode. Existing saved settings migrate to tile-skipping mode if
either old preservation option was enabled; otherwise the whole-chunk or full
reset choice is retained. Running jobs keep their original mode.

The invoking player's force chart is refreshed after each completed chunk, so
the minimap and remote map do not need a proximity update. Selected previously
uncharted chunks become charted.

Exclusions apply only to this operation. They do not change the surface's global
generation settings or prevent later enemy expansion, migration or scripted
spawns. Native generated nests and their spawned creatures are filtered as
generation occurs, including creatures spawned across chunk boundaries.
Unrelated neighboring nests are not suppressed. Other mods' generation
callbacks may also affect results.

Creep is captured for the whole eligible selection before generation begins.
A final pass in batches of four removes newly generated creep, including creep
that new nests place across selected chunk boundaries, and restores the saved
positions and amounts when preservation is on. Neighboring unselected creep
is not cleared. This covers native `enemy-decal`, `enemy-decal-transparent` and
`worms-decal`, `shroom-decal`, `lichen-decal`, `red-croton`, `red-pita` and
`muddy-stump` decoratives, matching Broom's creep classification. These shared
plant/lichen decorations count as creep even when naturally occurring within
selected chunks. Ordinary light/dark mud decals still follow **Decoratives**.
Mod-specific creep tiles are not included.

## Local installation

Requires Factorio **2.1**. Space Age is optional and adds its planet-specific
natural prototypes. Install the release ZIP in `%APPDATA%\Factorio\mods`, or copy
this folder there as `regenerate-chunk-tool`, excluding tests, ZIPs and `.git`.
Do not install both the folder and ZIP.

The source and issue tracker are on
[GitHub](https://github.com/wrenh/regenerate-chunk-tool).
Releases are available on the
[Factorio Mod Portal](https://mods.factorio.com/mod/regenerate-chunk-tool).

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
