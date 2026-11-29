# 0002 — Seeds shuffle every two-way warp, and only seeds proven to beat Red are exposed

Date: 2026-11-28 · Status: accepted

## Decision

- **Goal.** A seed is *beatable* if the logic proves the player can reach and win the Red battle on Mt. Silver (`EVENT_BEAT_RED`) from a new game. That covers Johto, the Elite Four, Kanto and all 16 badges.
- **Pool.** Every two-way warp is in the shuffle, including stairs inside dungeons, towers and multi-floor buildings.
- **Pairing unit: the door.** A door is the set of warp tiles on one map that share a destination. For example, warps 1 and 2 on a house mat both lead to `CITY#5`. Doors are paired, and a paired door stays two-way: if A leads to B, then B leads back to A. In the Crystal 1.1 data there are 388 maps and 1,312 warp tiles. 1,018 tile ends are exactly reciprocal, which makes 509 tile pairs. 288 are asymmetric, mostly the second tile of a two-tile mat. 6 use `destWarp = 0xff`, which means "back to where you came from". None are dangling.
- **Kept vanilla:**
  - the `0xff` warps and the maps that rely on them (Pokémon Center 2F, elevators);
  - true one-ways such as holes and pits;
  - anything the engine routes around the `warp.destination` hook: Fly, Dig, Escape Rope, the Magnet Train, script `warp` commands and connection edges.

  The logic still counts these as fixed edges.
- **Beatable only.** One seed function maps an input seed to the first derived seed that passes the logic check. The mod, the CLI and the AI testing layer all go through it. None of them can produce a seed that fails.
- **Proof.** For each seed the logic writes:
  - a sphere-by-sphere playthrough: what becomes reachable after each set of progression is collected;
  - a list of key areas with the sphere each one is first reached in;
  - a region graph colored by sphere.

  Every key area must be reached, and the goal must be reached.

## Consequences

- The `warp.destination` hook only rewrites (map, x, y). The engine's return-warp bookkeeping (`recordWarpBackup`, `player.warped.toWarp`) still describes the original warp (gen1recomp `src/world/gen2/World.lua` `World:takeWarp`). That's the reason the `0xff` warps stay vanilla. Revisit if an upstream hook lets a mod change `destWarp`.
- The logic needs a hand-written requirements catalog: obstacles, HM and badge gates, key items, story flags. It covers the whole game, Kanto included.
