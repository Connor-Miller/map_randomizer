# 0001 — A gen1recomp mod that reroutes warps through the `warp.destination` hook

Date: 2026-11-28 · Status: accepted

## Decision

- Build on **gen1recomp** as a mod. We don't do a ROM hack of pret/pokecrystal, and we don't fork the engine. A pokecrystal ROM-hack repo was set up first, then discarded.
- Target **Portable API 3** with `"games": ["gen2"]` (Gold, Silver and Crystal).
- Randomize by **rerouting at runtime** through the `warp.destination` hook. We don't rewrite each map's `warps` rows through `mod.content.maps`. The hook can redirect one door without owning the warp table. It also returns (mapId, x, y), and the engine refuses a destination it hasn't loaded.
- Develop against the engine **from source** (`~/source/repos/gen1recomp`, branch `dev`), with this repo symlinked into its `mods/`.

## Consequences

- Gen 2 support in the engine is still under construction. Recheck `docs/mod-api-gen2-compat.md` when the engine updates.
- The mod ships no ROM-derived bytes. `modkit lint` and `pack` enforce this.
