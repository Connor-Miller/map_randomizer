# 0009 — Whiteouts land in the last Pokémon Center entered; manual steps are named

Date: 2026-11-29 · Status: accepted

## Context

- **Whiteouts:** in the johto-12345 rerun the player blacked out after healing at a Pokémon Center and woke at home. The engine copies the cart (gen1recomp `World:updateWhiteoutSpawn`, `World:healPoint`):
  - Entering a Pokécenter-tileset indoor map from an **outdoor** map stores that outdoor map.
  - A whiteout lands on that map's spawn row if it is a town, or on its **first warp tile** if it is a route (not a spawn).
  - With nothing stored, the whiteout goes home.
  - `blackoutmod` overrides the stored map: Mr. Pokémon's house (Cherrygrove), the two ports and the Fast Ship.

  With shuffled doors a Center is often entered from indoors (so nothing is stored), or from a town or route region the player never stood in. ADR 0006's anti-strand rule assumed a blackout lands "at a Center healed at, or home", that is, somewhere already visited. The engine alone does not guarantee that, so the rule was unsound for those landings.
- **Manual steps:** the Unown chamber pits only open after a puzzle, and the logic treats the puzzle as free.

## Decision

- **The mod owns the whiteout destination.**
  - It records the last Pokémon Center 1F entered (`map.entered` into a Pokécenter-tileset indoor map with stairs to `POKECENTER_2F`), stored per save as `lastCenter`.
  - In `world.blacked_out`, which the engine emits before the warp reads `healPoint`, it sets the engine's `blackoutMap` to that Center. With no Center yet, it clears it.
  - A Center is not a spawn row, so the engine lands on the map's own first warp: the Center's exit mat, inside. A cleared value lands at home, the vanilla start.
  - `blackoutmod` values are replaced the same way.
  - This belongs in the mod because door shuffling is what breaks the cart's rule, and the strand proof needs a landing it can rely on.
  - With this, the anti-strand blackout escape is sound again: the landing is a region the player has stood in (or the start), and the induction over the player's history covers it.
- **Verified headless** through the real loader and API 3 event layer (`tests/engine_scaling_test.lua`), with the engine's own `World.healPoint` called on the result. **Not yet seen in a played game.**
- **Smallest clean upstream hook:** a `whiteout.destination` wrap around `World:healPoint` returning `{ map, x, y }`. The mod would then return the Center without writing `save.blackoutMap`, and the save field would keep the cart's meaning.
- **Manual steps:** `catalog.keyAreas` rows with `manual = true` (the four Unown puzzles, the Goldenrod switch puzzle) grant the names their gates need. `mod/logic/manual.lua` answers `steps`, `forRequirement`, `forCell` and `forRoute` for a driver that must stop and hand over.

## Consequences

- A save that blacked out before this change keeps whatever the engine stored. Every later whiteout uses the last Center entered.
- The engine's `save.blackoutMap` now means "last Pokémon Center entered" while the mod is on. A save converted to a cartridge would carry that map id.
