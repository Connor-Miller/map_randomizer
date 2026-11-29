# The bridge protocol

The bridge (`tools/bridge/`) is a gen1recomp `POKEPORT_DRIVER` that serves the running game over newline-delimited JSON on `127.0.0.1`. The MCP server (`mcp/`) wraps it for AI agents. Both are dev only (ADR 0003) and never ship in the packed mod.

| File | Role |
| --- | --- |
| `tools/bridge/driver.lua` | The driver: socket, command dispatch, frame timing. No engine reads. |
| `tools/bridge/adapter.lua` | Every engine-internal read and write. The upgrade-risk surface. |
| `tools/bridge/json.lua` | JSON codec (pure Lua, with a `null` sentinel). |
| `tools/bridge/preset.lua` | Pre-launch writer for the identity's `options.lua` (seed, mod on/off). |
| `tools/bridge/run.sh` | Launcher. Run `run.sh --help` for its options. |

## Timing

`main.lua` resumes the driver coroutine once per `Game:update(1/60)`, so one yield is one game frame. The driver polls the socket with zero timeouts on every frame. Between commands the game keeps running: NPCs walk, the clock ticks, and battles and text boxes wait for input. Commands that need time (`step`, `press`, `walk_to`, `screenshot`, ...) yield those frames themselves, and replies carry `frame`, the driver's frame counter.

`POKEPORT_SPEED` (`run.sh --speed`, or `set_speed`) runs N updates per rendered frame. Game logic is the same at any speed; only wall time changes.

Commands run one at a time, in arrival order. A long command (`walk_to`, a big `step`) holds later ones until it finishes.

## Wire format

Each request is one JSON object per line. `cmd` names the command, the other keys are its arguments, and `id` is echoed back.

```json
{"id": 1, "cmd": "walk_to", "x": 7, "y": 0}
```

Each reply is one line:

```json
{"id": 1, "ok": true, "cmd": "walk_to", "result": {...}}
{"id": 2, "ok": false, "cmd": "walk_to", "error": {"code": "not_ready", "message": "the overworld is not up (phase boot)"}}
```

Error codes:

- `bad_json`, `unknown_command`, `bad_request`: the request is wrong.
- `not_ready`, `busy`: the game is in the wrong state for the command.
- `capture_failed`, `checkpoint_failed`: the operation didn't complete.
- `internal`: a Lua error. It includes `trace` and is printed to stdout.

None of them stops the game. A malformed line gets `"id": null`.

Many replies use a **brief** shape:

```json
{"map": "PLAYERS_HOUSE_1F", "x": 9, "y": 1, "facing": "down", "moving": false, "busy": false,
 "screen": null, "dialogue": null, "choice": null, "in_battle": false, "frame": 263}
```

- `busy` is true while a text box, menu or battle is on the state stack, or while `World:busy()` holds (a script, scripted movement, or a map load).
- `screen` is the Lua module path of the top state, for example `src.ui.gen2.StartMenu`.
- `dialogue` is the text box lines on screen now.
- `choice` is `{labels, index}` while a YES/NO box is up.

Coordinates are map cells: x grows right, y grows down, and (0,0) is the map's top-left corner.

## Commands

### `ping`, `help`

```json
{"cmd":"ping"}  →  {"pong": true, "frame": 26}
{"cmd":"help"}  →  {"commands": ["advance_dialogue", "checkpoint_load", ...]}
```

### `state`

Optional arguments:

- `flags`: a name, or a list of names. A trailing `*` matches a prefix.
- `seed_detail`: when true, adds the mod's `summary` and `layout`.

```json
{"cmd":"state","flags":["EVENT_GOT_A_POKEMON_FROM_ELM","EVENT_GOT_TOTODILE*","NOPE"]}
```

```json
{"version":"crystal","phase":"play","ready":true,
 "map":{"id":"PLAYERS_HOUSE_2F","width":8,"height":6},"map_id":"PLAYERS_HOUSE_2F",
 "x":3,"y":3,"facing":"down","moving":false,"player_state":"normal",
 "busy":false,"busy_reason":null,"screen":null,"dialogue":null,"battle":null,
 "party":[],"bag":[],"badges":{"johto":[],"kanto":[],"count":0},"money":3000,
 "warps":[{"index":1,"x":7,"y":0,"dest_map":"PLAYERS_HOUSE_1F","dest_warp":3}],
 "game_frame":27,"frame":27,"speed":1,"held":[],
 "seed":{"mod_present":true,"mod_state":"loaded","mod_enabled":true,"seed":null,"input_seed":null,
         "option_seed":null,"has_layout":false,"has_summary":false},
 "flags":{"values":{"EVENT_GOT_A_POKEMON_FROM_ELM":false,"EVENT_GOT_TOTODILE_FROM_ELM":false},"unknown":["NOPE"]}}
```

Notes on the fields:

- **`party[]`**: `{species, name, level, hp, max_hp, status, types, item, egg, moves:[{id, pp, max_pp}]}`.
- **`bag[]`**: `{id, count}`.
- **`warps`**: the map's vanilla warp rows. They don't include the randomizer's reroutes. Those come from the mod's `layout` export, which `seed_detail` returns.
- **`dialogue`** (when a text box is up):

  ```json
  {"lines":["Is it Daylight","Saving Time now?"],"page":"Is it Daylight Saving Time now?",
   "page_index":1,"page_count":1,"typing":false,"waiting_for_button":false,"on_top":false,
   "choice":{"labels":["YES","NO"],"index":1}}
  ```

- **`battle`** (when in battle):

  ```json
  {"phase":"menu","message":null,"on_top":true,"wild":true,"tutorial":false,"trainer":null,
   "menu_index":1,"move_index":1,
   "player":{"species":"CYNDAQUIL","level":12,"hp":34,"max_hp":34,"moves":[...]},
   "enemy":{"species":"PIDGEY","level":4,"hp":18,"max_hp":18,"types":["NORMAL","FLYING"],...}}
  ```

  `phase` is one of `intro`, `menu`, `moves`, `resolving`, `forced-switch`, `submenu`, `evolving` or `done`. `message` is the line in the battle text box (for example `"CYNDAQUIL\nused TACKLE!"`).

- **`screen`**: `{name, depth, phase?, index?, cursor?, labels?, items?}`. Only `name` is always there. The rest appear when the screen object has fields with those names.

### `flags`

```json
{"cmd":"flags","names":["ENGINE_ZEPHYRBADGE","EVENT_BEAT_*"]}
→ {"values":{"ENGINE_ZEPHYRBADGE":false,"EVENT_BEAT_FALKNER":false,...},"unknown":[]}
```

### `press`, `hold`, `release`

The buttons are `a`, `b`, `start`, `select`, `up`, `down`, `left` and `right`.

`press` takes `button`, or `buttons` (a list of up to 64). Each button gets an edge, is held for `frames` (default 2), then released, and then `wait` frames run (default 4). Returns the brief shape.

```json
{"cmd":"press","buttons":["down","a"],"frames":2,"wait":8}
```

A direction you aren't facing only turns you. The next press steps. This is the engine's `turnArmed` rule.

`hold {button, frames?}`: with `frames`, the bridge holds the button for that long and then releases it. Without `frames`, the button stays latched until a `release {button}` or `release {}` (which releases everything). Returns the brief shape.

### `step`

```json
{"cmd":"step","frames":60}  →  brief
```

Runs that many frames with no input. The limit is 36000 frames.

### `walk_to`

```json
{"cmd":"walk_to","x":7,"y":0,"max_frames":3000}
```

Plans a path on the current map on foot and walks it one press at a time, re-planning after every step. The planner is ported from the engine's Gen 2 route bot. It handles:

- walls, and an NPC standing where it plans to step;
- one-way side walls, ledge hops and ice slides;
- warp tiles: it avoids them unless one is the goal.

It doesn't Surf.

On top of the brief shape, the reply has `ok`, `reason`, `goal`, `start`, `steps` and `frames`. `reason` is one of:

- `arrived`: you're on the cell.
- `warped`: the goal was a door, stair or warp tile. The bridge waits for the map load and the step off the stairs, then reports the new map.
- `facing_goal`: the goal cell is occupied (an NPC, a sign or a counter). You're next to it and facing it, so `press a` talks to it. This reason has `ok: true`.
- `interrupted`: a script, text box or battle took over. Comes with `busy_reason`.
- `no_path`: comes with `goal_cell` and `around` (the four neighbouring cells as `{x, y, kind: floor|wall|water|npc|warp|out_of_bounds, collision}`).
- `blocked`: the same cell refused three times. Comes with `blocker`.
- `map_changed`, `timeout`.

### `progress`

The completion tracker (ADR 0006). A run is complete when every battle in its scope is won, in any order. `full` is all 16 gym leaders, the four Elite Four members, Champion Lance and Red (22 battles). `johto` is the 8 Johto gym leaders, the Elite Four and Lance (13). The scope is the save's own, taken from the mod's `exports.scope`. `scope_source` is `default` (full) when the mod hasn't published one. The definition comes from `mod/logic/completion.lua`, the same file the mod uses. The bridge only reads the flags.

```json
{"cmd":"progress"}
```

```json
{"done":3,"total":22,"complete":false,"scope":"full","scope_source":"mod",
 "items":[{"id":"FALKNER","label":"Falkner","done":true}, "..."],
 "unknown_flags":[]}
```

`unknown_flags` lists any flag name in the definition that this game's flag table doesn't know. It should always be empty.

### `debug_teleport`

Dev/test only. It jumps to a cell through `World:warpToMapId`, the same path script `warp` uses, so it **bypasses** `warp.destination`. Use it to stand next to a door for a test. It never counts toward a proof run.

```json
{"cmd":"debug_teleport","map":"AZALEA_TOWN","x":21,"y":14,"facing":"up"}
```

It returns a brief state after the map load settles. Errors: `teleport_failed` (`unknown_map`, `no_world`, or the engine refused).

Exit mats inside buildings are carpet warps. `walk_to` onto the mat doesn't fire them. Stand on the mat and `hold` the direction toward the edge.

### `advance_dialogue`

```json
{"cmd":"advance_dialogue","max_presses":40}
→ {..brief.., "reason":"screen", "presses":12, "frames":924,
   "pages":["Oh, CHRIS…! Our neighbor, PROF.","ELM, was looking for you.", ...]}
```

Holds A while text types and taps A when a page waits for a button. It stops on one of these `reason`s:

- `choice`: a YES/NO box is up.
- `battle`.
- `screen`: a menu, or any screen that isn't a text box. For example, Mom's clock setter is `src.ui.gen2.InitClock`.
- `done`: the world is free.
- `max_presses` or `timeout`.

### `screenshot`

```json
{"cmd":"screenshot"}
→ {..brief.., "path":".../LOVE/crystal-dev/map_randomizer_bridge/shots/shot-00000228.png","bytes":3457}
```

An optional `path` writes the PNG there instead. The default directory is `<save dir>/map_randomizer_bridge/shots`, or `$BRIDGE_SHOT_DIR`. The image is the whole window, so a hidden window is 1024×768. Indoor maps show the engine's wide centred view, with dark void around the map. The game keeps running for the frame or two the capture takes.

### `checkpoint_save`, `checkpoint_load`, `checkpoints`

```json
{"cmd":"checkpoint_save","name":"before_gym"}  →  {..brief.., "name":"before_gym","path":".../map_randomizer_bridge/checkpoints/before_gym.lua"}
{"cmd":"checkpoint_load","name":"before_gym"}  →  brief, once the rebuilt world has settled
{"cmd":"checkpoints"}                          →  {"names":["before_gym","smoke"]}
```

A checkpoint is the ordinary save file under another name: `Game2:snapshotSave`, written with `SaveSerializer`, and loaded through `Game2:continueGame`, which is CONTINUE. It holds position, party, bag, flags, map scenes and `modData`, so it also holds the mod's state.

A running script, text box or battle isn't part of a save. `checkpoint_save` refuses while `busy` unless you pass `"force": true`, and a forced save reloads with that conversation gone. Names are 1–64 characters of `[A-Za-z0-9_-]`. Checkpoints live in the identity's save directory, so they survive restarts.

### `set_speed`, `quit`

```json
{"cmd":"set_speed","speed":7}  →  {"speed":4}
{"cmd":"quit"}                 →  {"quitting":true,"frame":2992}
```

The speed snaps to one of `GameSpeed.LEVELS`: 1, 2, 3, 4, 10, 20, 30, 50, 75, 100 or 200. `quit` flushes the reply, closes the sockets and ends the coroutine, and `main.lua` exits with code 0.

## Seed and mod state

The bridge reads the mod contract:

```lua
mod.exports = { seed, inputSeed, layout, summary = { spheres, keyAreas } }
```

It reads it through the loader's table, `game.mods.exports.map_randomizer`. `Loader:_loadMod` refreshes that table only when the entry chunk returns, so the mod must do one of these:

- set `mod.exports` during its entry chunk;
- later, mutate the existing table (`mod.exports.seed = ...`).

If it replaces `mod.exports` wholesale *after* load, the loader can't see the new table. Until the mod publishes, `seed` and `input_seed` are `null`, and nothing errors.

The `seed` mod option is read from `loader.modOptions.map_randomizer.seed` and shown as `option_seed`. The engine runs mod entry chunks inside `Game:load`, before it loads the driver, so the driver is too late to set an option. `run.sh --seed N` therefore writes `modOptions.map_randomizer.seed = N` into the identity's `options.lua` before launch (`preset.lua`). `--mods on|off` writes `modsByVersion.<version>.map_randomizer` the same way. The default is `on`, written on every launch; `--mods keep` leaves the file alone. Both writes persist in that identity.

## Engine internals the bridge depends on (upgrade risk)

Recheck these when the engine updates. All except the first two and the last are in `adapter.lua`.

| Dependency | Where | Used for |
| --- | --- | --- |
| `POKEPORT_DRIVER` coroutine contract: one yield per update, resumed with `(Game, driverHost)` | `main.lua` ~755, ~1144 | the whole bridge |
| `Game.driverSpeed`, read by `scriptedIterations()` | `main.lua` ~347 | `set_speed` |
| `Game.capturePath`, consumed in `love.draw` | `main.lua` ~1213 | `screenshot` |
| `package.loaded.socket`, after `require("src.link.Net")` | `src/link/Net.lua`; guard in `src/mods/Loader.lua` `callerIsMod` | the socket (see Traps) |
| `game.world.{map, player, events, mapSetup, playerState, updateFrame, vm}`, `World:busy`, `World:npcAt`, `World:engineFlag` | `src/world/gen2/World.lua` | position, busy, flags, pathing |
| `map.{id, warps, widthCells, heightCells}`, `Map:inBounds/cellCollision/warpAt` | `src/world/gen2/Map.lua` | map info, warps, pathing |
| `Permissions.{isWalkable, surfable, isWater, isIce, stepPermitted, ledgeFacings, isWarpCollision, carpetDirection}` | `src/world/gen2/Permissions.lua` | `walk_to` |
| `player.{cellX, cellY, facing, moving}`; `TURN_FRAMES = 4` | `src/world/gen2/Player.lua` | position, turning |
| `game.stack.states`, `stack:top()` | `src/core/StateStack.lua` | busy, screens |
| `TextBox` fields `isTextBox, pages, pageIndex, waiting, preWait, holdFrames, done, choice, stay, auto, visibleText()` | `src/render/TextBox.lua` | `dialogue`, `advance_dialogue` |
| `ChoiceBox.{labels, index}` | `src/ui/ChoiceBox.lua` | `choice` |
| `BattleState.{phase, message, menuIndex, moveIndex, tutorial, battle}`, `Battle.{player, enemy, wild, trainer, enemyParty}` | `src/ui/gen2/BattleState.lua`, `src/battle/gen2/Battle.lua` | `battle` |
| `game.save.{party, inventory, player.money, player.badges, player.kantoBadges}`; mon fields | `src/core/gen2/Save.lua`, `src/battle/gen2/Mon.lua` | party, bag, badges, money |
| `FlagIds.events/engine(game.data.gen2Constants)` | `src/core/gen2/FlagIds.lua` | flags by name |
| `game.input.{pressQueue, state}`; `Input:step` promotes synthetic presses | `src/core/Input.lua` | input |
| `Game2:snapshotSave`, `Game2:continueGame`, `Save.migrate/normalize`, `SaveSerializer.encode/decode` | `src/core/Game2.lua`, `src/core/gen2/Save.lua`, `src/core/SaveSerializer.lua` | checkpoints |
| `game.mods.{mods, exports, modOptions}` | `src/mods/Loader.lua` | seed info |
| `GameVersion.get`, `GameSpeed.clamp` | `src/core/` | version, speed |
| `options.lua` keys `modOptions`, `modsByVersion`; `tools/driver_preflight.lua` | `src/core/SaveData.lua`, `src/mods/Loader.lua` `_loadState` | `run.sh`, `preset.lua` |

## Traps

- **The require guard blocks `require("socket")` in a driver.** `src/mods/Loader.lua` treats any chunk whose source path isn't under the engine's `src/` as a mod, and mods need the `network` manifest permission for `socket`. The adapter takes luasocket from `package.loaded` after `require("src.link.Net")` (engine code, allowed) has loaded it.
- **Screens that draw their own text aren't readable yet.** `dialogue` reads `TextBox` only. Screens like `InitClock` and the menus report their module name and cursor, not their text. Take a `screenshot` to see them.
- **Stairs walk you one cell.** After a warp the engine steps the player off the stairs a few frames after the map load. `walk_to` waits for 12 calm frames before it reports.
