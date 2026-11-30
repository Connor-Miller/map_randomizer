# Map Randomizer

A [gen1recomp](https://github.com/bryanthaboi/gen1recomp) mod that shuffles where the doors and warps in Pokémon Gold, Silver and Crystal lead.

Status: seed logic and hook wiring in place (Crystal only). Every pairable door is shuffled two-way, and only seeds the logic proves beatable through Red on Mt. Silver are used. The reroute has been exercised through the engine's mod loader and hook dispatch (`tests/engine_hook_test.lua`), not yet in a played game. See [docs/logic.md](docs/logic.md).

## Seeds

Mod options:

- **SEED**: 0 = random.
- **SCOPE**: `FULL GAME` (goal Red) or `JOHTO` (goal Champion Lance; Kanto and everything after the league stay vanilla).
- **LEVEL SCALING**: `ON` (default) or `OFF`. Wild, trainer, static and league levels follow the badges you hold, so any order is playable. It's read at every battle, so it can be switched mid-run. `OFF` gives vanilla levels everywhere.
- **LEVEL CAP**: `OFF` (default) or `ON`, only with scaling on. No Pokémon gains EXP past the next required opponent's ace (the next gym, then each Elite Four member and Lance, then in the full game the Kanto gyms and Red), and a Rare Candy refuses at the cap (ADR 0012).
- **SUPER CANDY**: a reusable key item placed in the Key Items pocket of any save with scaling on. It raises every party Pokémon below the cap, or below the next opponent's ace with the cap off, one level at a time through the game's own move-learning and evolution.
- **NPC MARKERS**: `ON` (default) or `OFF`. A small bubble over everyone on the map who still has something for you: red `!` unbeaten trainer or static battle, amber `!` story NPC, blue trade, green `+` gift, yellow diamond item ball. It goes away once that's done (ADR 0013).

A save keeps the seed and scope it started with, so changing them takes a new game. The mod builds the layout at boot through `beatable(seed)`, which only accepts layouts that reach Red and cannot strand the player. It publishes `mod.exports = { seed, inputSeed, layout, summary = { spheres, keyAreas, strandings }, completion, status, markers }` for the AI bridge (`markers`: the current map's marked objects, `{ x, y, kind, label, object }`; `levelCap`, `levelCapOn`, `levelCapItem`; `completed`; `safeCenters`). The start menu's **GOALS** row shows run progress: 16 leaders, the Elite Four, Lance and Red, in any order.

Dev CLIs (LuaJIT, read the imported Crystal cache; set `CRYSTAL_CACHE` to the cache root if it isn't the `crystal-dev` identity):

```sh
luajit tools/seed.lua 12345            # beatable seed + spoiler: spheres, key areas (--doors lists every pairing; --scope johto)
luajit tools/seed.lua --vanilla        # the calibration run: the unshuffled layout
luajit tools/proof.lua 12345           # out/proof-[johto-]<seed>.{json,dot,html}; .svg too if Graphviz is on PATH (--scope johto)
luajit tools/inspect.lua map ROUTE_36  # warps, objects with flag names, coord events, regions (for catalog work)
luajit tools/audit.lua                 # objects/coord events that split a map's exits and the catalog does not cover
tests/run.sh                           # logic tests, plus the engine integration test if ../gen1recomp exists
```

## Develop

The engine is checked out next to this repo at `~/source/repos/gen1recomp`. This repo's `mod/` folder is symlinked into it as `gen1recomp/mods/map_randomizer`.

```sh
cd ~/source/repos/gen1recomp
tools/reimport.sh crystal --identity crystal-dev --rom ~/source/repos/map_randomizer/.roms/pokecrystal11.gbc   # once; needs `love` on PATH
POKEPORT_DEV=1 scripts/run.sh                            # F5 hot-reloads, backtick opens the console, F10 opens the mod manager
python3 tools/modkit.py validate mods/map_randomizer --base imported
python3 tools/modkit.py gen2check mods/map_randomizer
python3 tools/modkit.py lint mods/map_randomizer
python3 tools/modkit.py pack mods/map_randomizer          # makes the installable zip
```

On a fresh machine, clone `bryanthaboi/gen1recomp` (branch `dev`) next to this repo, then link it in:
`ln -s ~/source/repos/map_randomizer/mod ~/source/repos/gen1recomp/mods/map_randomizer`.
On Windows, use `mklink /D` or copy the folder.

To test without running from source, install the release app and drop the packed zip into its mods folder.

## AI testing layer

An AI agent can play the real game through the bridge (`tools/bridge/`) and the MCP server (`mcp/`). See [docs/bridge.md](docs/bridge.md) for the protocol and ADR 0003 for the design.

Run the game with the bridge by hand. It serves JSON lines on `127.0.0.1:8765`:

```sh
tools/bridge/run.sh                                   # crystal, identity crystal-dev, visible window
tools/bridge/run.sh --background on --speed 4 --seed 1234 --port 8765
tools/bridge/run.sh --mods off                        # vanilla game, for comparison
printf '{"cmd":"state"}\n' | nc 127.0.0.1 8765
```

`--seed` and `--mods` write the identity's `options.lua` before launch, because the mod reads its options while the engine boots.

Build and test the MCP server:

```sh
cd mcp
npm install
npm run build
npm test          # unit tests against a fake bridge
npm run smoke     # launches the real game hidden, plays a few steps through MCP, quits
npm run smoke:play  # the player tools on johto seed 12345 (see test/smoke-play.ts)
```

`smoke:play` covers the starter flow, a battle, `heal`, `buy`, `travel_to`, poison and `hp_low`, `fight` repeat, scaled levels, brief routes, `solve_puzzle` and `grind`, and (round 6) a faint in Karen's room, an Egg hatching mid-grind, stairs you stand on, the PC, a vending machine's menu and the Cianwood, Ice Path and Union Cave boulders. Its later segments start from playtest checkpoints with a stored layout (`j12345c-*`, `j12345d-*`, `j4242-*`) in the crystal-dev identity; the older `j12345-*` and `j12345b-*` saves predate stored layouts (each load rebuilds the layout with the current logic), so no segment uses them. Test setups use `debug_teleport` and `debug_party`, and targets are picked with `route_to`, so the seed's door layout doesn't matter. Set `SMOKE_ONLY=heal,buy` to pick segments. `SMOKE_PRESET=0` leaves the identity's `options.lua` alone (no seed or scope preset, mods kept as stored); every segment, `starter` included, passes that way, since the house and Elm's lab are never shuffled. Use `SMOKE_PORT` (8800+) to stay clear of a game on the default port.

Add it to Claude Code with this command:

```sh
claude mcp add map-randomizer -- node ~/source/repos/map_randomizer/mcp/dist/main.js
```

Or add it to a project's `.mcp.json`:

```json
{
  "mcpServers": {
    "map-randomizer": {
      "command": "node",
      "args": ["/Users/connor/source/repos/map_randomizer/mcp/dist/main.js"]
    }
  }
}
```

The tools fall into these groups:

- **Game and state:** `launch_game`, `stop_game`, `get_state`, `get_flags`, `get_progress`, `screenshot`, `checkpoint_save`, `checkpoint_load`, `list_checkpoints`, `set_speed`.
- **Raw input:** `press`, `step`.
- **Moving:** `walk_to` (with `on_encounter: "run"` and a poison HP guard), `take_warp`, `ride_elevator`, `route_to` / `travel_to` (planning and walking over the randomized door layout; `nearest: "POKECENTER"`; `trainers_left`; `key_area: "ELITE_FOUR"`), `league_next` (the next Elite Four member), `route_to({nearest: "MARKER"})` (the mod's "!" markers on this map, also in `get_state.markers`), `route_to({catch})` / `({learner: "WATERFALL"})` / `({wild_here: true})` (where to catch something). Walks climb waterfalls with WATERFALL.
- **People and services:** `talk_to`, `advance_dialogue` (with `answers` for YES/NO boxes and script menus; no to nicknames and phone numbers by default), `heal` (with `go`: Centers, Elm's lab machine, the Route 26 heal house), `buy`.
- **Battles:** `fight` (with `repeat`; a type-aware default move; stops at `fainted` or, with `shift`, `switch_offer` for `switch`), `run`, `switch`, `use_item` (field items such as ESCAPE_ROPE too), `battle_continue`, `grind`, `black_out` (lose on purpose to leave a pocket: `route_to` `hint: "blackout_only"`).
- **Party:** `teach` (TMs and HMs), `pc_deposit`, `pc_withdraw`, `pc_box`, `level_to_cap` (the mod's level-cap candy; `get_state` shows `level_cap` and `party_brief` marks `(cap)`; `grind` stops `at_cap`).
- **Testing aids:** `solve_puzzle` (Unown sliders, the Underground switch room, Strength boulders on any map: holes, or a path to `x, y`).
- **Tests only:** `debug_teleport`, `debug_party` (with `hatch`), `debug_map`, `debug_exports` (try a mod export before it lands), `grant_audit`.

Long tools carry a wall-clock budget a little under their MCP timeout and return `time_budget` instead of hanging; checkpoints keep the current map's pushed boulders. If a bridge is already running on the port (you started `run.sh` yourself), the tools attach to it instead of launching their own game.
