# 0005 — Seed logic: region graph, constructive shuffle, vanilla start

Date: 2026-11-28 · Status: accepted

## Decision

- **The logic runs on the player's data at runtime.** `mod/logic/` is pure Lua.
  Its inputs are cache-shaped `maps` and `tilesets` tables, so offline tools and the mod run the same code. In
  the mod the tables come from the `mods.loaded` payload's native `data`
  (`gen2Maps`, `gen2Tilesets`), with the warp hook's `ctx.maps` / `ctx.data` as a
  fallback. API 3's `mod.content` serves `maps` but refuses `tilesets` (no
  canonical record adapter), and the collision lives in the tilesets.
- **Nodes are regions, not maps.** Strongly connected cell sets, with
  requirement tags on the edges between them, as `goldwalk/mapgraph.lua` does.
- **Changeblock gates are catalog patches**, applied to the geometry with the
  changed cells as gated obstacles. Doors inside a patched block stay vanilla,
  because arriving before the change would put the player in a wall.
- **The shuffle is logic-aware and constructive.** It grows one world from the start.
  Each new door hangs off one the player can already use, and dead ends never
  close the frontier. A requirement-blind version of the same growth passed 0
  of 200 seeds; this one passes about 43%. `beatable()` retries derived seeds.
- **The start stays vanilla**: the player's house, Elm's lab, Elm's house and the neighbour's
  house. New Bark's only other ways out need the starter (the teacher) or
  Surf, so the starter always comes before any shuffled door. The logic does
  not model battles, and a party-less player in a trainer's sight line is not
  a state the cart was built for.
- **The Elite Four chain stays vanilla** and is one key area. The rooms lock
  behind you and open the next door by script.
- **Crystal only.** The catalog is Crystal's. On Gold or Silver the mod leaves
  warps vanilla and says so in `exports.status`.
- **Seed 0 means random, and the choice is kept per save** (`mod.save`
  `inputSeed`), so reloading a playthrough keeps its layout.

## Consequences

- 758 of 962 doors are pairable (379 pairs). The fixed ones and their reasons
  are in docs/logic.md.
- The sweep is monotone. Regions that cannot walk back to the start after a
  one-way drop are reported, not rejected. Revisit if playtests strand players.
- A mod that edits maps changes the layout a seed produces in game.
