# 0004 — The shipped mod lives in `mod/`, dev tools live beside it

Date: 2026-11-28 · Status: accepted

`modkit pack` packages every file in the mod folder except dot-directories. So:

- **`mod/`** is the packaged mod: `manifest.json`, `main.lua`, and `mod/logic/`. That folder holds the pure-Lua seed, shuffle and check core and the requirements catalog. The mod runs it at runtime to pick a beatable seed.
- **`tools/`** holds the dev-only LuaJIT CLIs: seed, check, proof graph and the bridge driver. They load `mod/logic/` directly, so offline proofs and the in-game mod run the same code.
- **`mcp/`** is the TypeScript MCP server.
- **`.roms/`** holds player-supplied ROMs. It's gitignored, and pack skips it because it's a dot-directory.
- The engine checkout links `gen1recomp/mods/map_randomizer` → `map_randomizer/mod`.
