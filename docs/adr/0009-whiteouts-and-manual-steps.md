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
  - With this, the anti-strand blackout escape is sound again: the landing is a region the player has stood in (or the start), and the induction over the player's history covers it. **Superseded by the amendment below:** that induction was circular.
- **Verified headless** through the real loader and API 3 event layer (`tests/engine_scaling_test.lua`), with the engine's own `World.healPoint` called on the result. **Not yet seen in a played game.**
- **Smallest clean upstream hook:** a `whiteout.destination` wrap around `World:healPoint` returning `{ map, x, y }`. The mod would then return the Center without writing `save.blackoutMap`, and the save field would keep the cart's meaning.
- **Manual steps:** `catalog.keyAreas` rows with `manual = true` (the four Unown puzzles, the Goldenrod switch puzzle) grant the names their gates need. `mod/logic/manual.lua` answers `steps`, `forRequirement`, `forCell` and `forRoute` for a driver that must stop and hand over.

## Consequences

- A save that blacked out before this change keeps whatever the engine stored. Every later whiteout uses the last Center entered.
- The engine's `save.blackoutMap` now means "last Pokémon Center entered" while the mod is on. A save converted to a cartridge would carry that map id.

## Amendment (2026-11-29): only safe Centers are remembered

- **The bug** (johto seed 12345, playthrough segment 3, checkpoint `j12345d-07-azalea-switches-done`):
  1. The player took the Ruins of Alph one-way drop (12,30) before talking to Kurt.
  2. They then healed at Olivine's Center, which is in the cut-off area, so the whiteout landing moved there.
  3. Kurt's house was now out of reach, and every gym route needs `KURT_TALKED`. The proof had said 0 strandings.
- **Why the proof missed it.** A region in the cut-off area counted as safe because the player could black out. The blackout landing was "the last Center entered", and that Center was in the same area. Its own safety rested on blacking out again, into itself. The induction over the player's history was circular.
- **The fix: remember only safe Centers.** At seed time, `Strand.check` runs in two phases.
  - **Phase 1** uses walking and Fly only: no blackout and no per-edge rule. The per-edge rule leans on the source region's safety, which may itself come from a blackout, so it can't be used here.
  - A Center is a **safe respawn** when phase 1 proves the node its whiteout lands on (the exit mat). From there, under only the names any player standing there must hold (necessary(n)), the start can be walked to.
  - **Phase 2** adds the blackout escape and the per-edge rule, and grows the same safe set.
  - The mod updates `lastCenter` only when the player enters a safe Center. Otherwise it keeps the previous safe Center, or home. A stored `lastCenter` that is not safe also lands at home.
  - The blackout escape now always lands where phase 1 proved a way home, with no reliance on blackout. Phase 2's induction is therefore sound.
- **Cost:**
  - No accepted layout changes. Phase 2 reaches the same least fixpoint as the old single check, so the pass rates and every derived seed are unchanged.
  - The seed search skips phase 1 (`noSafeCenters`). Only the final proof and the mod's load compute the safe Centers. That costs about +20% per attempt (full 111 → 133 ms, johto 37 → 47 ms, 200 seeds).
- **The usability cost:** on johto 12345 only Azalea's and Mahogany's Centers are safe. Most other Centers there need blacking out to get home, so a whiteout after healing elsewhere goes to the last safe Center or home. In vanilla all 22 (full) and all 11 (johto) Centers are safe.
- **Exports:**
  - `exports.safeCenters` lists the safe map ids.
  - `exports.unsafeCenter` is the Center just entered when it was not safe (cleared on entering a safe one), so a driver can say "healing here won't move your respawn".
- **Also:** `POKECENTER_2F` no longer counts as a Center. Its stairs are a 255 return warp, and before this change it matched and could become the landing.
- **Verified headless.** `tests/engine_scaling_test.lua` builds johto 12345 in the mod, then plays out:
  1. the drop, a heal at Olivine and a whiteout, which lands at home;
  2. a heal at Azalea, then Olivine, then a whiteout, which lands at Azalea.

  `tests/logic_test.lua` checks independently that every safe Center walks home and that Olivine's does not. Not yet seen in a played game.
- **A possible refinement** (not done): decide at runtime from the player's real flags instead of necessary(n). That would accept more Centers, but it needs a flag-to-name map in the mod.
