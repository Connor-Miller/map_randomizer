# 0003 — AI testing layer: a gen1recomp driver bridge behind an MCP server

Date: 2026-11-28 · Status: accepted

## Decision

- The real game runs under gen1recomp's **driver** mechanism. `POKEPORT_DRIVER=<file>` loads a coroutine, and each `yield` is one `Game:update(1/60)`. `POKEPORT_SPEED` sets the speed and `POKEPORT_BACKGROUND=1` hides the window. Our driver, `tools/bridge/`, serves a local JSON socket. LuaJIT inside LÖVE has luasocket, and drivers aren't sandboxed.
- **What the bridge exposes:**
  - state: map, position, facing, party, bag, badges, event flags, on-screen text, battle snapshot, active seed and screenshot path;
  - actions: press or hold buttons, step frames, walk to a tile, save or load checkpoints (the Gen 2 save-file checkpoints the engine's Gold route bot uses).
- **MCP.** A TypeScript MCP server (`mcp/`, Node ESM) wraps the bridge so an AI agent can observe, decide and act.
- **Dev only.** The bridge and the MCP server are never shipped in the packed mod.

## Consequences

- The engine has no Gen 2 console and no remote control. Its `mod.checkpoints` only works on Gen 1, so the bridge leans on the internal APIs the engine's own drivers use (`game.world`, `game.input`, `game.save`). That can break when the engine updates. The bridge keeps those reads in one adapter file.
