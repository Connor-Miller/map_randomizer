# map_randomizer — context

A gen1recomp mod that randomizes where warps lead in the Gen 2 games (Gold, Silver, Crystal).

## Glossary

- **gen1recomp / engine**: bryanthaboi/gen1recomp, a LÖVE2D/Lua remake of the Gen 1–3 games. It decodes game data from a ROM the player supplies. We don't fork it. We run it from source and load this mod into it.
- **Mod**: this repo. It's a folder with `manifest.json` and `main.lua` that the engine loads from `mods/<id>/`. Its mod id is `map_randomizer`.
- **Portable API 3**: the cross-generation mod API we target (`"api": 3`). It lets one entry file run on every game it claims.
- **Warp**: a door, staircase, cave mouth or other tile that moves the player to another map. A Gen 2 warp row is `{ x, y, destMap, destWarp, destGroup?, destMapNum? }`, and `destWarp` is a warp *number* on the destination map.
- **Reroute**: changing a warp's destination at runtime through the `warp.destination` hook, rather than patching map data.
- **Import**: the engine's one-time ROM decode into a private cache. Only canonical US ROMs pass the SHA-1 check.

See [docs/resources.md](docs/resources.md) and [docs/adr/](docs/adr/).
