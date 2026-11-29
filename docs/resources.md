# Resources

## Engine
- Repo (default branch `dev`): https://github.com/bryanthaboi/gen1recomp
- Releases (Windows, macOS, Linux, Android, iOS, Switch...): https://github.com/bryanthaboi/gen1recomp/releases/latest
- Wiki (modding book, tutorials 00–12, cookbook, developer setup): https://github.com/bryanthaboi/gen1recomp/wiki
- Official site and Discord (support, mods): https://gen1re.com, https://bois.icu. The README warns that gen1recomp[.]com is an impostor.

## Modding docs (in the engine repo)
- `docs/modding.md`: manifest spec, every API surface, Portable API 3
- `docs/mod-api-gen2-compat.md`: what Gold, Silver and Crystal serve. Warp row shape, `warp.destination`, `player.warped`, `map.entered`
- `docs/preparing-your-mod-for-gen2.md`: Gen 2 pitfalls, the gen2check tool
- `docs/modding/reference/registries.md`: every registry schema (`maps.warps` and the rest)
- `CONTRIBUTING-mods.md`: modkit, the sandbox, legal posture
- `docs/tiled-map-editing.md` and the Tiled build: https://github.com/bryanthaboi/tiled_gen1recomp/releases
- Code to read: `src/world/gen2/World.lua` (`World:takeWarp`, `resolveWarp`), `src/mods/`

## Tooling
- `python3 tools/modkit.py` (in the engine): scaffold, validate, gen2check, lint, pack, add-release-workflow
- LÖVE 11.5: https://github.com/love2d/love/releases/tag/11.5. The Homebrew cask is disabled, so install it to `~/Applications/love.app`.
- LuaJIT (`brew install luajit`), used by the engine's test runners (`luajit tests/run_modkit.lua`)

## Publishing
- Mod index (metadata-only PRs, with a submission helper): https://github.com/bryanthaboi/gen1recomp-mod-index
- Index site: https://bryanthaboi.github.io/gen1recomp-mod-index/

## Prior art
- Index entries: `ciddmandude@pokemon_randomizer`, `inmento@item_randomizer`, `inmento@randomized_gym_challenge`
- Gen 2 fork of the engine: https://github.com/UNDERdecoded/Gen2Recomped
- Original Crystal logic, for reading: https://github.com/pret/pokecrystal (`maps/*.asm` warp_event lists, `engine/overworld/warp_connection.asm`)
