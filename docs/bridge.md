# The bridge protocol

The bridge (`tools/bridge/`) is a gen1recomp `POKEPORT_DRIVER` that serves the running game over newline-delimited JSON on `127.0.0.1`. The MCP server (`mcp/`) wraps it for AI agents. Both are dev only (ADR 0003) and never ship in the packed mod.

| File | Role |
| --- | --- |
| `tools/bridge/driver.lua` | The driver: socket, command dispatch, frame timing. No engine reads. |
| `tools/bridge/adapter.lua` | Every engine-internal read and write. The upgrade-risk surface. |
| `tools/bridge/play.lua` | Composite commands for an AI player: walking, dialogue, battles, talking, services, travel. Timing and policy only; it reaches the game through the adapter. |
| `tools/bridge/logic.lua` | The bridge's read-only loader for `mod/logic/` (shared by routing and the level previews), and the scaled trainer preview. |
| `tools/bridge/sokoban.lua` | A pure multi-boulder Sokoban search for STRENGTH puzzles (Blackthorn Gym 2F). |
| `tools/bridge/route.lua` | Route planning over the randomized world, built from `mod/logic/` (dev-only read, like `progress`). |
| `tools/bridge/json.lua` | JSON codec (pure Lua, with a `null` sentinel). |
| `tools/bridge/preset.lua` | Per-launch writer for the identity's `options.lua` (seed, scope, mod on/off, any mod option) and its restore. |
| `tools/bridge/run.sh` | Launcher. Run `run.sh --help` for its options. |

## Timing

`main.lua` resumes the driver coroutine once per `Game:update(1/60)`, so one yield is one game frame. The driver polls the socket with zero timeouts on every frame. Between commands the game keeps running: NPCs walk, the clock ticks, and battles and text boxes wait for input. Commands that need time (`step`, `press`, `walk_to`, `screenshot`, ...) yield those frames themselves, and replies carry `frame`, the driver's frame counter.

`POKEPORT_SPEED` (`run.sh --speed`, or `set_speed`) runs N updates per rendered frame. Game logic is the same at any speed; only wall time changes.

Commands run one at a time, in arrival order. A long command (`walk_to`, a big `step`) holds later ones until it finishes.

**Wall-clock budget.** Every request may carry `budget_s` (default 600). At 90% of it the long loops (`walk_to`, `travel_to` hops, battle loops, `fight` repeat, `grind`, `advance_dialogue`, the boulder solver) stop with `reason` (or `stopped`) `time_budget` and a normal reply; at 100% any wait rejects with error `time_budget`. Either way the game is left where it stopped (buttons released), so call again. The MCP server sends `budget_s` a little under each tool's own timeout (`budgetFor` in `mcp/src/server.ts`: at least 10 s or 5% under), so a call always answers before the client gives up. The boulder search yields a frame every 100 positions so the budget can fire during it.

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
- `menu` (only when one is up) is the rows of a script's own menu (`src/ui/gen2/ScriptMenu.lua`: a vending machine, the Dragon Shrine quiz). Answer it with `advance_dialogue` `answers`.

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

- **`screen`**: `{name, depth, phase?, index?, cursor?, labels?, items?, entries?, text?, value?, kind?}`. Only `name` is always there. The rest appear when the screen object has fields with those names: `entries` from a `rows` / `entries` list (the PACK, item PCs, marts: id, name, count, price), `text` and `value` from `pageText()` / `display()` (the clock setter: `"What day is it?"`, `" SUNDAY"`), and `kind: "mart"` with `money`, `quantity`, `confirm` for marts.
- **`party_brief`**: one line per Pokémon, `"CYNDAQUIL L6 21/21"` (plus a status, and ` (cap)` when it is at the mod's level cap). Every brief reply carries it as `party`.
- **`level_cap`**, **`level_cap_on`**: the mod's level cap (`exports.levelCap`, a number or a function of the game; `exports.levelCapOn`, a boolean or function, taken as on when only a cap is given). Both `null` when the mod publishes no cap.
- **`respawn`**: where the next whiteout lands, `{map, x, y, source}` (see `heal`).
- **`hm_free`**, **`layout_warning`**: the save's FIELD MOVES option and the mod's warning when a stored layout fails today's logic (both also under `seed`, with `layout_check`: `{logicVersion, from, beatable, strandings}`).
- **`screen.submenu`** (the party list with a Pokémon's submenu open): `{rows, labels, index, slot}`: the row ids (field moves, STATS, SWITCH, MOVE, ITEM, CANCEL) and what each shows. Under hm_free, when the HM rows don't fit the cart's 8, the mod shows one row, id `MAP_RANDOMIZER_FIELD_MOVE`, label `FIELD MOVE`, which reopens the submenu as the held HMs plus CANCEL.
- **`dead_end`**: the mod's dead-end hint (`exports.deadEnd`, ADR 0015): `{stuck, respawn, respawn_label, reason, warning, map}`; `warning` names a gym whose win starts the Rocket takeover (`PRYCE` in `j4242s-23`, reason "winning here starts the Rocket takeover; Goldenrod closes"), which `route_to`'s `after_win` (`takeover: true`) matches. Worked out on a frame after a load. The mod gives `warning` only when the gym is not itself a dead end (`mod/ui/qol.lua` checks `stuck` first), so in a pocket gym such as Cianwood Gym it is null even when the win starts the takeover (johto 505, Chuck as the 7th badge; a mod gap, reported, not changed here): `route_to({key_area})`'s `after_win` (`takeover: true`) says it there. From the Hall of Fame on (its map, or the ceremony or credits screen up) the mod's hint is not recomputed and kept naming Lance's room as stuck (johto 505), so the bridge reports `{stuck: false, hall_of_fame: true, note}` instead.
- **`door_log`**: `{found, total}` from `exports.doorLog`; the `door_log` command lists the pairs `{from, to, from_map, to_map}` (optional `map` filter). Saves from before the log start at 0.
- **`return_item`**: the mod's RETURN WING item id (`exports.returnItem`).
- **`markers`**: the mod's "!" markers on the current map (`exports.markers`: a list of `{x, y, kind, label}`, a table keyed by map id, or a function of the map id), cleaned to `{x, y, kind, label}`; `[]` when it publishes none.
- **`battle.enemy_slot`** / **`player_slot`**: which party member is out on each side (`Battle.enemyIndex` / `playerIndex`), so two Pokémon of one species are told apart.
- **`seed`** also has `layout_source`, `logic_version` and `layout_warning` from the mod's exports.
- **`level_band`**: the mod's expected level band for the badges held, `exports.levelFor[badges]` (`{center, min, max, gymAce}`), or `null` when the mod publishes none. On MEDIUM or HARD it is the mod's `exports.scaling.band` instead, with `difficulty` (ADR 0017). `level_band_badges` is the count used.
- **`nearby_trainers`**: every trainer object on the map: `name`, `x`, `y`, `facing`, `sight`, `sight_cells` (what it sees now; empty once beaten), `party_levels` (scaled, see route_to's trainer levels), `vanilla_levels`, `party_species`, `scaled`, `beaten`, `movement`.
- The brief shape also carries `picture` (`{species}` while the picture box waits) and `party`.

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

Water is crossed by SURF when a party Pokémon knows it and you hold the FOG badge (`World:partyMoveUser`, `FieldMoves.hasBadge`). The step onto water faces it, uses the field move (`World:useFieldMove`, the field-move menu's path), reads the text answering yes, and lets the surf script carry you on; water cells cost 3 extra steps while you're on foot. When a planned walk fails on a sliding-ice map, it falls back to the logic's own ice planner (`mod/logic/ice.lua` `Ice.route`, with what you hold) and presses that sequence. It steers around `coord_event` cells (scene triggers like Route 32's "Wait up!") at the same extra cost, unless the cell is the goal. By default it prefers paths outside unbeaten trainers' sight lines: those cells cost 40 extra steps, so the direct way is still taken when there is no other (`avoid_trainers: false` turns this off). A trainer standing still counts the way it faces now; one that turns or walks (`NPC.MOVE` SPINRANDOM_*, WANDER, WALK_*) counts all four ways, since it can face you by the time you pass (as `route_to`'s `trainers` already assumed; the walk used to steer round its facing of the moment only). `on_encounter` is `stop` (default) or `run`: with `run`, a wild battle on the way is run from (up to 5 tries) and the walk carries on, and each one is listed in `encounters`. Before each try, when the escape isn't sure (your in-battle Speed under the enemy's: `Battle:effectiveSpeed`, paralysis included; `Battle:runRollVanilla`) and the enemy's next hit (`P.threat`, as `fight`'s `lethal_risk`) could knock the lead out, it switches to the bench Pokémon that best survives that hit twice, the switch's free hit and a failed run's (`guard_switch` on the encounter; one that survives only one hit is at the same risk a turn later: johto 505's Quilava, switched into a Raticate's Hyper Fang, fainted on the next failed run) or, with none, stops with `reason: "battle"` and a `note` (`run.stopped: "lethal_risk"`). A plain text on the way ("REPEL's effect wore off.") is read and the walk goes on (`messages`).

```json
{"cmd":"walk_to","x":45,"y":12,"on_encounter":"run"}
→ {..brief.., "ok":true, "reason":"arrived", "encounters":[{"species":"PIDGEY","level":5,"outcome":"run"}]}
```

`hp_guard` (default 5, 0 = off) stops the walk with `hp_low` before a step when a **poisoned** Pokémon is at or under that HP. Overworld poison drains 1 HP every fourth step (`DoPoisonStep`) and can faint it. The reply's `hp_low` names the Pokémon and suggests a cure. A run from an encounter resets the `max_frames` budget, so encounters don't eat the walk.

On top of the brief shape, the reply has `ok`, `reason`, `goal`, `start`, `steps` and `frames`. `reason` is one of:

- `arrived`: you're on the cell.
- `warped`: the goal was a door, stair or warp tile. The bridge waits for the map load and the step off the stairs, then reports the new map. A warp to the same map (GOLDENROD_UNDERGROUND #4 → #3) is detected from the jump in position and carries `same_map: true`.
- `facing_goal`: the goal cell is occupied (an NPC, a sign or a counter). You're next to it and facing it, so `press a` talks to it. This reason has `ok: true`.
- `battle`: a wild or trainer battle started. Comes with `battle` (the snapshot). The bridge waits through the transition swirl first, so the battle is on screen. A step that lands just as an encounter rolls reports `battle`, never `arrived`.
- `trainer`: a trainer's sight line caught you (the "!" scene is running). Comes with `trainer` (see `nearby_trainers`).
- `interrupted`: a script or text box took over. Comes with `busy_reason`.
- `no_path`: comes with `goal_cell` and `around` (the four neighbouring cells as `{x, y, kind: floor|wall|water|npc|warp|out_of_bounds, collision}`).
- `blocked`: the same cell refused three times. Comes with `blocker`.
- `hp_low`: see `hp_guard`.
- Calls are recognised by the caller box or the "RING!" page. `vm.curPhoneCaller` is never cleared after a call, so a later script such as a trainer's intro is not a call.
- A phone call that rings mid-walk is read out, declining any "register my number?" prompt, and the walk goes on. Calls are listed in `calls`.
- When the walk fails with `no_path` or `blocked` because someone stands in the way, `blocked_by_npc: { name, sprite, x, y, trainer, hint: "talk_to" }` names the first NPC on the path you'd take if nobody stood anywhere (Eusine at Burned Tower B1F (10,12), say). `money_change` appears when money moved.
- `map_changed`, `timeout`.

### `progress`

The completion tracker (ADR 0006). A run is complete when every battle in its scope is won, in any order. Completion is sticky: the bridge passes the mod's `exports.completed` (battles already recorded) as the third argument to `Completion.evaluate(getFlag, scope, stored)`, so the Elite Four and Lance stay done after entering the Indigo Plateau Pokemon Center 1F clears their flags. `full` is all 16 gym leaders, the four Elite Four members, Champion Lance and Red (22 battles). `johto` is the 8 Johto gym leaders, the Elite Four and Lance (13). The scope is the save's own, taken from the mod's `exports.scope`. `scope_source` is `default` (full) when the mod hasn't published one. The definition comes from `mod/logic/completion.lua`, the same file the mod uses. The bridge only reads the flags.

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

Exit mats inside buildings are carpet warps. `walk_to` onto the mat doesn't fire them; `take_warp` does.

### `advance_dialogue`

```json
{"cmd":"advance_dialogue","max_presses":40,"answers":["no","yes"]}
→ {..brief.., "reason":"screen", "presses":12, "frames":924,
   "pages":["Oh, CHRIS…! Our neighbor, PROF.","ELM, was looking for you.", ...]}
```

Holds A while text types and taps A when a page waits for a button. Three kinds of wait show no page arrow and are handled too:

- a **jingle page** ("CHRIS received POKéGEAR."): `TextBox:sfxHeld` reads no input until the sound ends, and audio runs on the wall clock, so at a high speed it holds for thousands of frames. The bridge waits it out on the wall clock (up to 15 s), without counting presses or frames, then presses.
- the **picture box** (the starter's picture in Elm's lab): a world-level `waitbutton` under `pokepic` (`World.waitButton`), with nothing on the stack. It's pressed, and logged as the page `[picture of CYNDAQUIL]`.
- anything else: when nothing at all has changed for 40 frames while a text box is up, it presses A.

`answers` answers, in order, YES/NO boxes (`"yes"`, `"no"` or a 1-based row) and script menus (`src/ui/gen2/ScriptMenu.lua`, picked with its own `finish(index)`: a 1-based row, the row's label, or the start of it, case and punctuation ignored, so `"SODA POP"` picks `SODA POP     ¥300`). Each is recorded in `answered` with the question page. It stops on one of these `reason`s:

- The forget-a-move list (`src/ui/gen2/MoveDeleter.lua`, after "yes" to "delete an older move?") takes the next answer as a move row: `answers: ["yes", 2]` drops move 2; a non-number backs out.
- `choice`: a YES/NO box or a script menu is up and no answer is left; for a menu the reply carries `menu` (its rows). Safe defaults with no answer given: a nickname question ("Give a nickname to TOGEPI?", an Egg hatching), a phone-number question ("register", "number", "phone"), and any question inside a phone call (Mom's "save some money?": the call was noticed by its caller box or "RING!" page) are answered no, so `travel_to` reads the call out and carries on.
- An Egg's hatch animation (`src/ui/gen2/EggHatchAnim.lua`, timed, reads no input) is waited through.
- A phone call's caller box (`src/ui/gen2/CallerBox.lua`) between pages is waited through, not reported as a screen. `checkpoint_save` reads out a ringing call before saving.
- `battle`.
- `screen`: a menu, or any screen that isn't a text box. For example, Mom's clock setter is `src.ui.gen2.InitClock`.
- `done`: the world is free.
- `max_presses` or `timeout`.

### `take_warp`

```json
{"cmd":"take_warp","x":7,"y":7}  →  {..brief.., "ok":true, "reason":"warped", "mat":"down"}
```

Walk onto the warp at (x, y) and go through it. A door, stair or cave mouth fires on arrival. An exit mat (a carpet, `World:checkCarpetWhileStanding`) is held toward its edge until it fires. Standing on a (non-mat) warp already, as you do after arriving by stairs or a ladder, it steps off to a free neighbour and back on. `reason` is `warped`, `mat_did_not_fire`, or any `walk_to` reason.

### `talk_to`

```json
{"cmd":"talk_to","x":3,"y":1,"answers":["yes"]}
→ {..brief.., "reason":"done", "pages":["Hello! Welcome to our POKéMON CENTER.", ...],
   "answered":[{"question":"Shall we heal your POKéMON?","answer":"yes"}],
   "talked_to":{"x":3,"y":1,"from":{"x":3,"y":3},"facing":"up","across_counter":true}}
```

`talk_to` reads out a phone call that rings before the A press, and reports `money_change`. `talk_to` never drops down a one-way ledge unless you pass `allow_one_way: true`. When a drop is the only way, `reason` is `one_way_only`. With it allowed, `warn` says when the drop put the nearest heal point out of reach, or 4 or more hops further away.

A person who walks about (WANDER, WALK_*) is aimed at where they stand now: when nobody is on `x, y`, the target is the live object whose object row (its home cell, `NPC.new`'s `homeX`/`homeY`, the cell `trainers_left` and the map's objects list) is `x, y`, and if they step off while you walk up it goes after them again (up to 4 tries). `talked_to` then has their live `x, y` and `listed` (the cell you gave). The Rocket Hideout's password grunts wander after their battles, and `talk_to` on their listed cells pressed A at an empty cell (`nothing_there`, johto 505 and 606).

Picks the nearest cell next to the target, or two cells back across a counter (a counter doubles an A press's reach, `CheckFacingObject`). With SURF usable (`A.fieldMoveOpts`, as `walk_to`), a water cell beside the target counts and the path may surf: the red Gyarados at Lake of Rage (18,22) used to give `no_path` while `walk_to(18,23)` surfed there (johto 202); live from `j303-26` it surfed to (18,23) and the battle began. It walks there, faces the target, presses A and runs `advance_dialogue`. `reason` is an `advance_dialogue` reason, `nothing_there` (nobody answered, e.g. the NPC walked off), `no_path`, or the walk's reason.

### `heal`

At a heal point: `talk_to` it and answer yes. Returns the `talk_to` reply plus `healed` (every Pokémon at full HP), `heal_point` (`nurse`, `machine` or `heal_house`), `party_before` and `party`. Error `no_nurse` elsewhere.

The heal points were found by scanning the cart's map scripts (the imported `scripts.lua`) for `special HealParty`, then keeping the repeatable ones:

- every Pokémon Center nurse;
- Elm's lab healing machine (bg_event (2,1));
- the Route 26 heal house teacher (2,3).

The other hits are one-time scenes (the Cherrygrove rival, Lance in the Rocket base, the Slowpoke Well, Red) or pocket rooms (the S.S. Aqua). Mom doesn't heal in Crystal.

When the mod publishes `exports.safeCenters` (the Centers a whiteout can land at) and this Center isn't one, `warn` says healing here won't move your whiteout respawn. `respawn` is where the NEXT whiteout lands (`respawn_at` has `{map, x, y, source}`, as `state.respawn`): the mod's last safe Center (its `mod.save` `lastCenter`, kept only while it is in `exports.safeCenters`), on that Center's exit mat, else home (the save's spawn row); without the mod, the engine's `World:healPoint`. `last_whiteout` is where the last one landed this session (`exports.lastWhiteout`; the mod never clears it, so `checkpoint_load` does).

Inside the Elite Four rooms `heal({go:true})` returns `ok: false, reason: "in_league"` with the planner's `note` (heal with items between rooms; no trip, no RETURN WING hint). With `"go": true` it first runs `travel_to({ nearest: "HEAL" })` (`centers_only: true` for `POKECENTER`), running from wild battles (`on_encounter`, default `run`). When poison trips the HP guard on the way, it first checks whether the heal point is close enough to reach on the HP left (`R.stepsToHeal`: the whole walk in steps, hop by hop over the logic's cells, from here to each exit, from each arrival on, and to talking range of the heal point, against 4 steps per HP: `cured` says "none needed"); if so it spends nothing and goes on without the guard. The old guess (only within one hop: the first exit plus 12) spent the last two Potions one hop from the Route 26 heal house (johto 303). `route_to({nearest})` returns the same figure as `walk_steps` (21 from Cianwood City's flypoint to the Olivine Center's nurse, live from `j303-23`). Otherwise it uses a cure or the smallest potion from the bag (ANTIDOTE, FULL_HEAL, POTION, SUPER_POTION, HYPER_POTION, FULL_RESTORE) and goes on. With none, it goes on without the guard. `travel.used_on_the_way` lists what was spent. The talk to the nurse at the end has no HP guard (`hp_low` one step from the counter used to stall it). When the trip can't get there for a reason other than a battle (a puzzle, a pocket) and the RETURN WING is in the bag with a safe Center as the respawn, the reply has `hint: "return_home"`. Before it goes, it checks the plan's hops for unbeaten trainers whose sight the walk can't steer round (`route_to`'s per-hop `trainers`): with any, it stops with `ok: false`, `reason: "trainers_on_way"`, `trainers` (`{map, x, y, name, party_levels, facing, hop}`), `heal_point` and a `note`, and walks nowhere; heal with items, beat them, or pass `anyway: true` to go regardless. Johto 505 blacked out on a `heal({go:true})` from Olivine Lighthouse 5F with the party at 2–28 HP: the way down crosses Sailor Kent's sight on 4F ((7,14), facing left over the only way to the 3F stairs). Live from `j505-17-amphy` (6F) it now stops at once: `trainers_on_way`, SAILOR KENT on OLIVINE_LIGHTHOUSE_4F (7,14), hop 3.

```json
{"cmd":"heal","go":true}
→ {..., "healed":true, "map":"CHERRYGROVE_POKECENTER_1F", "travel":{"hops":2,"used_on_the_way":["POTION","POTION"]}}
```

### `buy`

```json
{"cmd":"buy","item":"POKE_BALL","count":1}
→ {..brief.., "ok":true, "bought":1, "spent":200, "money":0, "problem":null,
   "stock":[{"id":"POKE_BALL","name":"POKé BALL","price":200}, ...]}
```

Inside a mart: talk to the clerk (`SPRITE_CLERK`, or `SPRITE_PHARMACIST` for the Mahogany shopkeeper, or the one at an explicit `x`, `y`). Then it drives `src/ui/gen2/MartMenu.lua`: BUY on the top menu, the row (by setting the list index), the quantity, YES on the price, then out. `problem` is set when the mart doesn't sell the item or you can't afford it. Nothing is bought then, and `stock` still lists the shelf. While a mart is open, `state.screen` shows `kind: "mart"`, `entries` (id, name, price), `money`, `quantity` and the current `text`.

### Battles: `fight`, `run`, `switch`, `use_item`, `battle_continue`

```json
{"cmd":"fight","move":"EMBER"}
{"cmd":"fight"}                                  // strongest move with PP left
{"cmd":"run","attempts":5}
{"cmd":"switch","slot":2}
{"cmd":"use_item","item":"POTION","target":1}
{"cmd":"use_item","item":"POKE_BALL"}
{"cmd":"battle_continue"}
```

```json
→ {..brief.., "stopped":"action", "outcome":"ongoing",
   "text":["Wild SENTRET appeared!","Go! CYNDAQUIL!","CYNDAQUIL used TACKLE!","A critical hit!",
           "Enemy SENTRET used DEFENSE CURL!","Enemy SENTRET's DEFENSE went up!"],
   "chose":{"move":"TACKLE","slot":1}, "battle":{...,"waiting_for":"action"}, "party":["CYNDAQUIL L6 21/21"]}
→ {..., "stopped":"ended", "outcome":"win",
   "text":["CYNDAQUIL used TACKLE!","Enemy SENTRET fainted!","CYNDAQUIL gained 40 EXP. Points!","CYNDAQUIL grew to level 7!"]}
```

Each action works straight after a trainer spots you or you talk to one: if no battle is up yet but a script is running, it reads the intro text and waits through the transition first (the text is prepended to `text`). `use_item` counts a running script as that only when an unbeaten trainer's sight line holds you (otherwise it is `busy`, a field use). Each action first plays the battle forward to the action menu: intro lines, send-outs, the previous turn's tail. Then it makes its choice through the battle screen's own semantic entry points (`BattleState:chooseMenu`, `chooseMove`, `useItem`; a party slot through the party list's `onChoose`), never by steering the cursor. Then it plays the turn out to the next decision:

- It taps A through every line and the level-up stats box. Taps, not a held A: those boxes read button edges.
- It answers the yes/no prompts by policy: nickname no; the trainer's "change Pokémon?" offer `shift` (default no). A level-up's new move with a free slot is learned by the battle itself. At a full moveset ("Delete an older move to make room for X?", `BattleState:askForget`; the move is `pendingLearn.move`) `learn` answers, with the same forms as `level_to_cap` (`P.learnSpec`): `{MOVE: slot 1-4 or "no"}` keyed by move id or printed name (an unknown key is refused before anything is chosen), `"no"` (decline every one on purpose), a slot (the first prompt) or a list (in order; a `fight` repeat or a `grind` consumes it across turns and battles). With no answer for that move it **stops** with `stopped: "choice"`, `learning` (the move id), `mon` (`{slot, name, moves}`) and a `note`, and leaves the question open: call `fight` or `battle_continue` again with `learn` and it answers it and plays on (`grind` stops with `reason: "choice"` and the same fields). The old default (no, stop learning) dropped moves for good, since Gen 2 has no move relearner. An evolution's new move after the battle (the field learn flow) is answered the same way.
- When your Pokémon faints, `on_faint` decides: `"stop"` (default) returns `stopped: "fainted"` at the prompt ("Use next POKéMON?" in a wild battle, the forced party list in a trainer battle) with the turn's full text; answer it with `switch(slot)` (`chose.after_faint: true`), which plays on. `"next"` sends the first healthy Pokémon (or `next_mon`); `"run"` flees a wild battle. `grind` uses `"next"`. The forced list is told apart by the party menu's prompt string (`WhichPKMNString`; `BattleState.lua` opens it with `prompt = "which"`).
- During an evolution it never presses B.

`fight` with `"repeat": true` keeps fighting until the battle ends or `until` trips. `until` is one of:

- `end` (default);
- `hp_below:N` or `hp_below:N%`: your active Pokémon's HP;
- `status`: it got a status.

`max_turns` defaults to 30. Two guards stop it before your next move:

- `hp_below_next`: with `hp_below`, another hit like the last one would take you under half the line (chip damage that only just crosses it is left to the line itself, checked before the next move; a turn with an enemy critical hit doesn't count).
- `lethal_risk`: the enemy's next turn could faint your Pokémon (on by default; `lethal_risk: false` turns it off). It is checked before each move, for the matchup out now. `P.threat` takes the largest of the enemy's damaging moves **with PP left** at the top damage roll (`Damage.calc`, no crit; Magnitude as 150; fixed damage at its value, Super Fang half your HP; multi-hit ×3, double-hit ×2), plus this turn's damage over time on you (poison and burn 1/8, Toxic n/16, Curse 1/4, Leech Seed 1/8, Nightmare 1/4). Dream Eater counts only against a sleeping Pokémon and Snore only from a sleeping enemy (both fail otherwise). A hit seen earlier raises a move's figure only when the same enemy landed it on the same Pokémon with that move, without a critical hit (the turn's text: "A critical hit!" after an `Enemy`/`Wild` user line), with the turn's damage over time taken off; the old rule kept the biggest hit ever seen from that enemy, usually a crit and sometimes on another Pokémon, and stopped fights a normal hit would not finish. The hit just taken no longer stops the loop by itself. A newly sent-out enemy is checked the same way before your next move. The reply's `threat` is `{move, hit, dot, total}` (`move` ends in `(seen)` when a remembered hit set it); a turn with an enemy crit has `crit_taken`.

Each turn records `hit_taken`. With repeat, the reply carries `turns` (one entry per turn: `move`, `you`, `enemy` HP and the turn's text joined with " / ") and `stopped_by` instead of `text`:

```json
{"cmd":"fight","repeat":true,"until":"hp_below:25%"}
→ {"stopped":"ended","stopped_by":"ended","outcome":"win","turns":[
    {"turn":1,"move":"TACKLE","you":"17/23","enemy":"18/22","text":"PSYCHIC NATHAN wants to battle! / PSYCHIC NATHAN sent out GIRAFARIG! / Go! CYNDAQUIL! / CYNDAQUIL used TACKLE! / Enemy GIRAFARIG used TACKLE!"},
    ...]}
```

Battle text is de-duplicated. A long line pages on with its last row carried to the top of the next page (`BattleState:showPages`), so a page that starts with the previous page's last row continues that line.

A move with no PP falls back to the strongest move with PP (`chose.fallback` says so). When every move is dry, FIGHT itself submits STRUGGLE (`chose.move: "STRUGGLE"`, as `BattleState:chooseMenu` does). A move list left open by a refused choice is backed out of (`BattleState:cancelMove`) before the next action.

Enemy switches are told apart by party slot (`battle.enemy_slot`) and by the enemy's table identity, not species. With a named `move`, the trainer's next Pokémon after a faint (the old one's table at 0 HP) is a plain send-out: `repeat` carries on with the same move (the turn has `sent_out`), so a 5-Pokémon trainer is one call; the "change POKéMON?" offer still stops only with `shift: true`. It stops with `enemy_switched` when the trainer switched while its Pokémon still stood, or when the newcomer is immune to the named move (`Damage.typeMultiplier` 0; the turn's `note` says so).

The trainer's "Will you change POKéMON?" (`waiting_for: yes_no`, `prompt: switch_offer`) is answered no unless `shift: true`; then the command stops with `stopped: "switch_offer"` (or sends `next_mon`), and `switch(slot)` answers it (`chose.after_offer`). The party list it opens (`prompt = "which"`, like the forced list) is told apart from a faint by the active Pokémon's HP (`prompt: "shift"`), so it is never reported as `fainted`.

With no `move`, `fight` picks the move with PP expected to hit this enemy hardest: the damage the battle's own formula gives (`Damage.calc` on both battlers' stats and stat stages, STAB from `Battle:battlerTypes`, the type rows of `Battle:matchupsAgainst`, a mid roll, no crit) at an average power (Magnitude 71, Present 52, Return/Frustration from happiness, Hidden Power 70, multi-hits ×3, double hits ×2, Triple Kick ×6), capped at the HP the enemy has left, × accuracy. Fixed-damage moves count in HP the same way (BattleCommand_ConstantDamage, `Effects.fixedDamage`): Seismic Toss and Night Shade do the user's level, Sonic Boom 20, Dragon Rage 40, Super Fang half the target's HP, Psywave about ¾ of the level on average; only an immune type stops them. Scored by power they never won (Seismic Toss's power byte is 1): johto 505's Machoke used a resisted Karate Chop on Golbat instead of a 37-HP Seismic Toss. Two moves that both knock the enemy out tie on accuracy, so a sure Dragon Rage beats an 80% Hydro Pump on a target with 30 HP left. Without stats to work with it falls back to power × matchup × STAB. When no move with PP can damage the enemy (Normal moves into a Ghost) it doesn't swing anyway: it stops with `stopped: "no_effective_move"` (no move made) and a `note` naming the immunity, the status moves left and how far STRUGGLE is ("only once every move is at 0 PP (62 PP left)"); `grind` runs from such a wild Pokémon. Live: Totodile (Scratch, Rage, Leer) against a Mt. Moon trainer's Gastly in `f4242-02`. It never picks Selfdestruct/Explosion or an OHKO move, a move the target is immune to (×0), the Disabled move (`Battle:volatile(mon).disabled`), Dream Eater on an awake target or Snore while awake; with nothing damaging left it picks a harmless move. A named move with no PP falls back to the default in a single `fight` (`chose.fallback`), but with `repeat` it stops with `stopped_by: "move_unavailable"`. The `until` guard is checked before each move as well as after (`hp_below` with the active Pokémon already under the line: no move, `acted: false`).

`stopped` is `action` (your next turn), `ended` (see `outcome`: `win`, `lose`, `run`, `caught`, `fled`, `draw`), `fainted` (above), `move_unavailable` (a named move the Pokémon out now doesn't have; `note` lists its moves, and the text so far is kept), `time_budget`, or a prompt the policy doesn't cover (`yes_no`, `party`, `pack`, `screen`). A named `move` is looked up on whichever Pokémon is out at each turn. With `repeat`, `stopped_by` is the `stopped` value or `enemy_switched` (a named move was given and the trainer switched by choice, or sent in a Pokémon immune to it: choose again), `lethal_risk`, `hp_below`, `hp_below_next`, `status`, `max_turns` or `time_budget`. `run` refuses in a trainer battle. At the wild "Use next POKéMON?" after a faint, `run` answers NO, which is the game's own run (`BattleState:answerUseNextMon(false)` → `Battle:tryRun`; a failed one says "Can't escape!" and opens the forced party list): `chose.at: "use_next_mon"`. After a catch, every battle command pages through the new Pokédex entry (`BattleState:openDexEntry`, two A presses, logged once as `[new Pokedex entry]`) and answers the nickname prompt no, so nothing is left on screen. Trapped (`Battle:switchLocked`: your Pokémon is Wrapped or Bound, or the enemy used Mean Look), `run`, `switch` and a walk's `on_encounter: "run"` stop with `stopped: "trapped"` (a walk: `reason: "trapped"`) instead of spending turns on "Can't escape!"; a switch the party list refuses closes the list. At a trainer's switch offer (`stopped: "switch_offer"` with `shift: true`), `switch(slot)` accepts it and any other action declines it and goes ahead (`fight` makes its move). `buy` with no `x, y` on a map with several clerks (Goldenrod Dept Store 2F) tries them nearest first until one sells the item (`clerks_tried`). `use_item` outside a battle first tries the PACK's field arm (`World:useFieldItem`: ESCAPE_ROPE, REPEL, BICYCLE, SQUIRTBOTTLE, ITEMFINDER, rods); its "nowhere" refusal is `ok: false, reason: "refused"` with a `note` (an Escape Rope works only in a CAVE or DUNGEON, and needs a remembered exit). Anything else goes through `Game2:usePartyItem` on `target` (default slot 1); an item that does nothing says so in `note`.

`state.battle` gains `waiting_for`: what the battle is waiting for right now, worked out from `BattleState:update`'s early-return ladder. It is one of:

- `action`: the FIGHT/PKMN/PACK/RUN menu;
- `move`: the move list;
- `button`: a line, the stats box or an item result;
- `yes_no`: a prompt; `prompt` says which (`nickname`, `switch_offer`, `use_next_mon`, `forget_a_move`, `stop_learning`, `choice_box`);
- `forget_slot`, `party`, `pack`, `dialogue`, `evolution`;
- `animation`: the intro slide, typing, an animation or the HP drain;
- `ending`.

### `route_to`, `travel_to`

```json
{"cmd":"route_to","key_area":"BUGSY"}
{"cmd":"route_to","map":"EARLS_POKEMON_ACADEMY"}
{"cmd":"route_to","map":"AZALEA_GYM","assume":["SURF"],"avoid_wild":true}
{"cmd":"route_to","nearest":"POKECENTER","brief":true}
{"cmd":"route_to","trainers_left":true}
```

`brief: true` (the MCP tool's default) gives one short line per hop: `{ map, door, to, exit {x, y, mat?, dir?}, arrival, warn? }`. `warn` collects the trainers whose sight the walk can't steer round (scaled levels), unheld requirements and manual steps. A 37-hop plan is about 5.5 KB brief against 11.8 KB in full.

A `key_area` target goes all the way to the key area's cell (next to it and facing it when a person stands there), not just its map. `nearest: "POKECENTER"` targets the nurses and `nearest: "HEAL"` every heal point (see `heal`); either picks the cheapest. Plans carry `warn` (and `cut_off` on the hop, `CUT OFF:` in brief) when a step crosses an edge after which no heal point is reachable without blacking out; a one-way edge after which you can never get back to where it started (a forward search from where it lands never reaches its start: the Mt. Mortar 1F drop into the Mahogany Gym / Cianwood PC pocket, which has a heal point inside and so used to pass), naming the next respawn; or a one-way edge (no way straight back) that raises the distance to the nearest heal by 4 or more hops. A hop into the Route 43 Gate while its Rockets stand there, arriving facing up or down, carries `toll` (`{cost: 1000, money, affordable, hop}`, and a `toll:` warning); `travel_to` pays it as the scene runs and lists it in `tolls_paid`. The gate's scene is disarmed once paid, but Route 43's own map callback (`Route43CheckIfRocketsScene`) re-arms it every time Route 43 loads until the hideout is cleared, so a hop into the gate after an earlier hop into Route 43 counts as armed whatever the scene says now (johto 202 paid twice on one line with one warning); a route that pays more than once says how many times. Example: the Ruins of Alph drop at (6,27) takes the nearest heal from 4 to 12 hops. The distance comes from a reverse search from every heal point over the edges you can use now. A hop into a map with a forced battle carries `forced: [{ species, level, vanilla_level, escape }]`. It reads the logic's forced-battle data when there is some (`mod/logic/forced.lua` `forMap`, or `catalog.forcedBattles`); the level is the scaled one (`scaledLevel`, or `Scaling.preview("static", ...)`), else vanilla. Without such data there is no `forced` field. `nearest: "MARKER"` (or `marker: "<kind>"`) returns, instead of a plan, the mod's markers on this map (`exports.markers` holds the current map's only), nearest first by walking `steps` (`null` when unreachable, e.g. behind a counter: `talk_to` it). `trainers_left: true` (with `limit`, default 40, and optional `map`) returns, instead of a plan, every unbeaten trainer that has spawned (and Red, a script rather than a trainer object, while he stands in Silver Cave Room 3: class `RED`, member 1) (its object's event flag, `Events:objectVisible`) and that is reachable with what you hold through the logic's gates (Route 30's battle demo, for instance), nearest first by door hops, with `levels` (scaled) and `vanilla_levels` (and, on the map you stand on, `now`: the cell a trainer who walks about stands on, when that is not its listed one):

```json
→ {"count":152,"trainers_left":[{"map":"RUINS_OF_ALPH_OUTSIDE","name":"PSYCHIC NATHAN","x":4,"y":20,"levels":[5],"vanilla_levels":[26],"hops":0}, ...]}
```

```json
→ {"ok":true, "hops":2, "scope":"johto", "layout":"mod exports", "target":"EARLS_POKEMON_ACADEMY",
   "steps":[
     {"kind":"door","from_map":"CHERRYGROVE_CITY","door":"CHERRYGROVE_CITY#2","shuffled_to":"ECRUTEAK_CITY#12",
      "exit":{"x":29,"y":3,"warp":2,"mat":null},"to_map":"ECRUTEAK_CITY","arrival":{"x":37,"y":7},
      "trainers":[],"wild":false,"needs_before":[],"req":null,"held":true},
     {"kind":"door","from_map":"ECRUTEAK_CITY","door":"ECRUTEAK_CITY#4", ...}]}
```

The graph is the logic's own region graph (`mod/logic/world.lua`, built from the game's `gen2Maps` / `gen2Tilesets`). The door layout comes from the mod's `exports.layout`. If the mod hasn't published one, it is rebuilt from the save's stored seed and scope (`modData.map_randomizer`) with `logic/seed.lua`, the way `tools/seed.lua` does. With no seed at all it is the vanilla layout; `layout` says which. The search is a cheapest-path search over region edges, cost 1 per door, warp or connection. `avoid_wild` adds a cost for wild areas.

Requirements are evaluated against what the player holds now:

- party, badges (`ENGINE_*BADGE`) and bag items;
- story flags mapped from the catalog's grant names in `route.lua` `STORY` (any the game lacks are listed in `unmapped_flags`);
- `HM_USER_<MOVE>` = a party Pokémon knows the move;
- the catalog's derived capabilities (CUT, SURF, TAKEOVER, ...).

`assume` adds names on top.

What each step carries:

- `exit`: the cell to walk to. `mat` is the direction to push on an exit mat; for a `connection`, `dir` is the edge to step off.
- `trainers`: unbeaten trainers (from the map's objects and their beaten flags) whose sight the walk to the exit can't steer round. The walk is planned the way `walk_to` walks, over the map's land cells with each sight cell costing 40 extra steps, and a trainer is listed when its sight covers that cheapest path. A standing trainer sees the way it faces; a spinner or walker sees any way. (It used to list any trainer whose sight touched the shortest path, including ones the walk goes round.)
- `needs_before`: in-map requirements on the way, like CUT or SURF.

**Trainer levels** (`trainers`, `nearby_trainers`, `trainers_left`) are what the mod will field. They come from the mod's read-only `Scaling.preview("trainer", class, party, badges, pokemon)` in `mod/logic/scaling.lua` (with `Scaling.party` as the fallback), counting the 16 `EVENT_BEAT_*` badge flags and not counting a gym leader's own badge, with the difficulty window (`exports.scaling.window`, ADR 0017; Hard's extra members are not listed). When `exports.scaling.on` is false, or the mod has no scaling, they are vanilla. `vanilla_levels` is always there.

Boulder pushes the player can make (STRENGTH held) count as pending manual steps the same way: a route across Blackthorn Gym 1F's bridges forms, and `travel_to` stops with `manual_step` at the gym. A walk that fails on a known puzzle map (Blackthorn Gym, Ice Path B1F/B2F) is also reported as `manual_step`. So is a walk that fails on any map where the logic lists a boulder puzzle (`Manual.boulders(world, map)`) or where a boulder stands in the way: `manual.how` is `solve_puzzle({x=..,y=..})` with the walk's goal (`manual.target`); a ladder or door stays the target (Union Cave B1F's (3,11)), and only a person's cell moves to a free cell beside it (`R.puzzleGoal`). `avoid: [map ids]` keeps a route out of those maps.

**Strength boulders that reset.** A boulder that only stands in the way (`Manual.boulders` kind `path`: Slowpoke Well B1F, Union Cave B1F, Cianwood Gym) goes back to its cell every time the map loads, so each crossing is another `solve_puzzle` stop (three at the Slowpoke Well in one johto 202 run). A walk edge whose requirement names STRENGTH costs 6 more in the search, so a route goes round when a way round is not much longer, and a route that still crosses one warns `Strength boulders on <map>: they go back every time the map loads...` (live: `route_to(CIANWOOD_GYM 4,2)` from `j303-26`).

**Password doors.** The Rocket Hideout's locked doors open when read with the passwords known (bg_events: B3F (10,9) `TeamRocketBaseB3FLockedDoor`, both passwords; B2F (14,12) `TeamRocketBaseB2FLockedDoor`, HAIL GIOVANNI), which the logic counts as open once the requirement is held (catalog patches `rocket_b3f_door` / `rocket_b2f_door`). When a walk on one of those maps fails with `no_path` and the door is still shut, `travel_to` reads it once (`talk_to` from the cell below it, facing up) and goes on; without the requirement it stops with `manual_step` (`manual.how` says what to do) instead of a bare `no_path` beside the wall (johto 202, `travel_to(HAIL_GIOVANNI)`). Live from `j303-26` teleported to B3F with `assume: ["ROCKET_PASSWORDS"]`: `manual_step` with the door's `how`; `talk_to(10,9)` from (10,10) read "The door's closed… It needs two passwords to open." The open path (passwords held) was not played live: no checkpoint reaches the hideout.

**Security cameras.** Rocket Hideout B1F has five camera coord_event pairs (`TeamRocketBaseB1F.asm` `SecurityCamera1a`…`SecurityCamera5`) that call Rocket grunts down on you until the secret switch, a BGEVENT_READ at (19,11) read from (19,12) facing up, sets `EVENT_TURNED_OFF_SECURITY_CAMERAS` and every `EVENT_SECURITY_CAMERA_n`; once the base is cleared (`EVENT_TEAM_ROCKET_BASE_POPULATION`) they do nothing. Johto 505 and 606 fired three to five of them before reading the switch by hand. Now `travel_to` (and `heal({go:true})`, which travels) on B1F with the cameras on first walks to (19,12) and reads the switch (`talked` lists it), once per call, then plans on. The first pair, (24,2)/(24,3), fills the corridor from the Mahogany Mart stairs, so a first visit meets it on any way: that battle stops the call as any battle does, and the next `travel_to` goes for the switch again. If the switch can't be read (no way to (19,12)) it stops with `manual_step` and the `how`. A plan that passes B1F with the cameras on carries a `warn` saying so. `ignore_puzzles` skips it.

**Ilex Forest's Farfetch'd.** HM01 comes from the charcoal master only after the Farfetch'd is herded home (`EVENT_HERDED_FARFETCHD`), which no walk does: `travel_to({key_area: "ILEX_CUT"})` stops on ILEX_FOREST with `manual_step` (`id: "ILEX_FARFETCHD"`, `how` with the by-hand sequence) until then, and `solve_puzzle` there does it (see `solve_puzzle`).

**Fly.** The logic graph has no Fly edges (the strand proof counts Fly only as a way home), so plans used to suggest a whiteout or a 19-hop Surf where Fly takes a few presses (johto 101). When FLY can be used now (`A.canFly`: the STORM badge and a user from `World:partyMoveUser`, which the mod answers with any Pokémon under hm_free while HM_FLY is in the bag), every outdoor node (`world.outdoorNodes`: ROUTE and TOWN maps, `CheckOutdoorMap`) gets an edge (cost 3) to each visited flypoint's landing cell (`A.flyPoints`: `World:flyPoints`, the rows `_FlyMap` lets the cursor stop on, with `landmarks.spawns`). Indoors, the plan walks out first. A fly hop is `kind: "fly"` with `fly: {spawn, town, map}` (brief: `door: "FLY to <town>"`), the plan has `uses_fly` and a warning, and one-way warnings skip it. Fly edges count everywhere in the plan, so pocket hints (`blackout_only`) and one-way warnings see Fly as a way out. `fly: false` plans on foot. `travel_to` flies with `P.flyTo`: the FLY field move the way the party menu's row starts it (`World:useFieldMove` queues it, `World:runQueuedFieldMove` opens the picker), the picker's row for the spawn (`Pokegear.flyIndex`) and A; a row the picker lacks backs out with B (`cant_fly`). Live from `j303-23` (HM_FLY given by `debug_give` as a fixture, STORM held): `route_to(CIANWOOD_CITY)` was one fly hop and `travel_to` landed at (23,44) in one call; from the Olivine Center, `route_to(AZALEA_TOWN)` walked out and flew.

**Big objects (logic 08afb7c).** Snorlax in Vermilion City covers (34,8)–(35,9). The engine's `World:npcAt` answers for all four cells, so `debug_map` draws them as `N` and walks stop at him (`no_path`, `blocked_by_npc: BIG_SNORLAX`). The planner, on the logic's 2×2 footprint, routes round him: from (38,9) on a new full-scope seed-4242 game, west Vermilion is 16 hops by way of Route 11 east, and `dead_end.stuck` is false (Route 11 is the way out).

**RETURN WING (ADR 0015).** A key item the mod gives once per save. `use_item("RETURN_WING")` or `return_home` runs it (the mod's item record through `Game2:usePartyItem`): it Teleports to the mod's safe respawn Center, indoors too, with no heal and no money lost. `use_item` waits for the queued effect, reports the move (`ok`, `from_map`, `used: 1`, `consumed: 0`: a key item stays in the bag) and keeps the wing's own text; a refusal ("You're already at that CENTER.", or before any safe Center) comes back as `ok: false, reason: "refused"` with that text. `route_to`'s failure hints say `hint: "return_home"` first when the wing is in the bag and the respawn is the mod's safe Center (`blackout_alternative` keeps what the hint would be otherwise). Live from `j4242s-24` (Mahogany Gym after Pryce, `dead_end.stuck`): `return_home` landed at Indigo Plateau's Center; a second call was refused with the wing's text.

**The catalog flag table** (grant name -> flags) is the mod's `mod/ui/held.lua` (`Held.STORY`, `ITEM_ALIAS`, `BADGES`), loaded through the logic loader, so the bridge's planner and the mod's dead-end hint read the save the same way.

**hm_free (FIELD MOVES: BADGE ONLY, ADR 0014).** The save's value comes from the mod (`exports.hmFree`; `state.hm_free`, `state.seed.hm_free`). `route.lua` builds its logic world with it (`Seed.world(..., {hmFree})`, cached per scope and value), so plans drop the learner requirement of the seven HM field moves and keep the HM and the badge; `help` stops asking for a learner. The walker needs nothing special: every "who can use it" goes through `World:partyMoveUser`, which the mod's `fieldmove.eligibility` hook answers with the first non-egg party Pokémon when the HM is in the bag. Live, on a new game launched with `options: {hm_free: "on"}` and HM_SURF / HM_CUT / HM_STRENGTH / HM_FLASH plus their badges given by `debug_give` (Cyndaquil alone, which learns none of them): `walk_to` surfed off New Bark Town and cut Route 29's tree at (30,9), and `route_to(CLAIR)` asked for no learner. Through the real UI, with four HMs the party list's submenu read `FIELD MOVE, STATS, SWITCH, MOVE, ITEM, CANCEL` (a screenshot shows the label, not the id); its list read `CUT, SURF, STRENGTH, FLASH, CANCEL`, and SURF there surfed. Rock Smash and Headbutt are TMs and still need a learner.

**Cut and Whirlpool on a walk.** With CUT (or WHIRLPOOL, surfing) usable, `planPath` treats a Cut tree (`Permissions.isCutTree`) or a whirlpool as passable at a small extra cost, and the step clears it first (`World:useFieldMove`, which reads the facing tile, then "yes"). Whirlpools are not verified live.

**Waterfall.** With WATERFALL usable (RISING badge and a party Pokémon that knows it), the walker's planner treats "up" from the water at a waterfall's foot as one move to the first cell above the column (`slideRest`), and the step runs HM07 (`World:useFieldMove("WATERFALL")`, "yes", the scripted climb). Live from `j4242s-26` at Tohjo Falls: (12,15) to (9,5) in 9 steps. `debug_map` draws waterfall cells as `|`.

**Goals on ice.** A goal cell someone stands on (Pryce at (5,3)) can't be stepped into on ice, where a slide only stops at its rest cells: `walk_to` then walks to the free cell next to it it can stop on, nearest first, and faces it (`facing_goal`, `via`). `travel_to({key_area:"PRYCE"})` from Mahogany Gym's door now arrives.

**After a win.** A key-area target whose grants change the world on the way out (Pryce's badge is the 7th: TAKEOVER puts Rockets in Goldenrod) is checked: if, with its grants added, the key area can no longer reach where you set out, or reaches less than half of what it could, the plan carries `after_win: {grants, cut_off, reach_before, reach_after, takeover}` and a warning (`j4242s-23`: 682 areas before, 51 after). A win that starts the takeover without cutting you off (a gym that is already a pocket: Cianwood Gym with 6 badges in `j505-31-chuck-gym`, where the mod's `dead_end.warning` is null too) still carries `after_win` (`cut_off: false, takeover: true`) and a "starts the Rocket takeover" warning.

**Pocket rooms** (the shared POKECENTER_2F, the trade rooms: `catalog.pocketMaps`) have no edge in the logic graph. `travel_to` started in one leaves by its first warp (the return stairs; hop kind `pocket_exit`) and plans from there.

**Elite Four.** The league rooms are not in the planner. `travel_to({key_area: "ELITE_FOUR"})`, or `travel_to` to a league room, hands over to `league_next`.

A pending puzzle counts as passable for planning only when what it needs is held now (its key area's `req`: STRENGTH for Ice Path B1F's boulders); otherwise its grants are missing like any requirement, so a route through it reports `missing` instead of walking into a pocket to a `manual_step` (`j4242s-05`: no more route to HM Strength through Ice Path B1F). A pending puzzle grant (a manual step or a boulder push not yet done on the live flags) is never `held`: a need it covers carries `held: false` and `manual`. `travel_to` stops with `manual_step` when the plan still needs such a puzzle further on, as soon as it stands on the puzzle's map or before the LAST one-way hop on the way to it (earlier one-way hops are part of getting there: from Mahogany PC, the Mt. Mortar drop on the way to Blackthorn's boulders no longer stops it), so it never takes Blackthorn Gym 2F's hole (8,7) into the 1F pocket with the boulders still up. `trainers_left` and the heal checks use the strict set (no pending puzzles at all).

**Manual steps** are puzzles the logic counts as solvable once reached (`mod/logic/manual.lua`: the Unown sliders, the Goldenrod switch puzzle). Each grants a name (`UNOWN_PUZZLE_OMANYTE`) that a gate needs. A grant not yet done (for the sliders, `EVENT_SOLVED_*_PUZZLE` unset) is treated as passable for planning. The step that crosses it carries `manual` (`id`, `label`, `map`, `panel`, `how`). `travel_to` stops there with `reason: "manual_step"` unless you pass `ignore_puzzles`.

When nothing is reachable with what you hold, `ok:false` and `reason:"requirements"`, with `missing` (the names in the way) and the `steps` of the route that would work. That route comes from the same search with every requirement waived, where each unmet one costs 50 (a long detour), so it needs the fewest things you lack; and when you stand in a pocket (the next respawn can't be walked to from here) a **whiteout** to the respawn is one more edge out (cost 10; a `whiteout` step, `via_whiteout: true`). Before, the waived search took the nearest gates (Goldenrod Gym after Whitney, `j303-04`: `missing [CUT, SURF]`, when the way on was a blackout and CLEARED_SLOWPOKE_WELL) or, where no edge at all leads on (Kurt's House, `j303-20`), said only `unreachable` with no `missing` and no hint; both now name the real gate and the hint. `reason: "unreachable"` is left for goals no edge reaches even after a whiteout. Either failure gets `hint: "blackout_only"`, `respawn` and a `note` when the goal is reachable from the next respawn ("the route is N hops") or the waived route starts with the whiteout ("the way on still needs X"), the respawn isn't reachable from here, and `black_out` can lose a battle here (reachable wild encounter cells, or an unbeaten trainer you can walk up to: `P.blackoutFeasible`). With nothing to lose to it is `hint: "stuck"`: a softlock, reload a checkpoint (Blackthorn Gym 1F's pocket in `j4242r-16`). `travel_to`'s `no_route` carries the plan's `hint`, `note` and `via_whiteout`.

A `key_area` you can walk to whose own requirement you don't hold (JASMINE before JASMINE_RETURNED: the walk is there, the battle is not) is `ok: false`, `reason: "key_area_requirements"`, with `missing`, `steps` and a `note`; it used to be `ok: true` with only `key_area.req_held: false` (johto 101), and `travel_to` walked there for nothing. `assume` plans past it. `missing` names what the requirement mentions and you don't hold (RADIO_CARD during the takeover, `(not TAKEOVER | CLEARED_RADIO_TOWER)`: `CLEARED_RADIO_TOWER`); a gate that only closes is named as it reads (`not HELP_LANCE`). When the key area can't be reached either (`reason: "requirements"` or `"unreachable"`), its own unmet requirement is added to `missing` and given as `key_area_missing`, so the gates on the way are not all it reports.

**Inside the Elite Four.** From a member's room (not the Indigo Center), any target outside the chain is `ok: false`, `reason: "in_league"` with a `note`, and no hint: each room's entrance is sealed behind you (the room scripts `changeblock` it shut, which the logic graph doesn't model), so the old plans went through Will's closed door, and the RETURN WING or a whiteout ends the league run (the Indigo Center clears the beaten members' flags). Targets in the chain (`ELITE_FOUR`, a room) still plan; `travel_to` walks them with `league_next`.

`nearest: "POKECENTER"` / `"HEAL"` prefers a heal point from which you can walk back to the map you are on (with what you hold now, no pending puzzles): from Mt. Mortar 1F (`j4242r-02`) it picks Goldenrod's Center over the Cianwood pocket and lists `skipped_heal`. When none lets you come back (Blackthorn Gym 2F, `j4242s-09`: every Center is past Victory Road's one-way drop) the plan says `no_return` and `note_heal`, with `respawn_returns` when a whiteout's respawn does lead back; `heal({go:true})` then stops with `reason: "no_return"` instead of walking off, unless `anyway: true`. (Round 9's "never takes a one-way step" test let this one through: the drop was judged with pending puzzles counted as a way back.)

Each source also has `odds`, from the game's own tables (`data.gen2Encounters`): grass per time of day (`MORN`/`DAY`/`NITE`: `slot_pct` = the species' share of encounters with slot odds 30/30/20/10/5/4/1, `rate` / `rate_pct` = the map's encounter rate per step out of 256, `levels`), water `any` (slots 60/30/10). Diglett's Cave by day is `rate_pct: 2`. `at` is a cell in the source's region, `needs` what catching there still takes (`CAN_CATCH` = Poké Balls, a rod) while `reachable` / `hops` only say you can walk there; `cells_here` lists the nearest encounter cells on this map you can walk to now (grass, cave floor, water with SURF). Catch queries return, instead of a plan, the logic's encounter sources (`Catch.build`'s optional key areas `GRASS:` / `WATER:` / `FISH_<ROD>:<map>`), nearest first with `hops` and `reachable` (with what you hold now), or `missing`: `{"catch":"POLIWAG"}`, `{"learner":"WATERFALL"}` (`Catch.learnerSources`: species whose family learns the move, and `starter_family_learns`), `{"wild_here":true}` (this map's sources and their species). `limit` defaults to 20. When an HM has nobody who can learn it, `help` names the first few learner sources.

Each trainer `trainers_left` lists is checked with this same plan (`route_to({map, x, y})`), so it never lists one `route_to` would refuse; those go to `blocked` with `missing`, or `reason: "manual_step"` when a puzzle is on the way, or `reason: "no_path"` when the trainer is on this map and no cell next to them (or across a counter) can be walked to.

`travel_to` takes the same target, plus `on_encounter` and `max_hops`. It re-plans after every hop, then walks to the exit and goes through: `take_warp` for doors, stairs and mats, a step off the edge for connections. It stops and says where, with `reason`:

- `arrived`;
- `battle` or `trainer` (a trainer walking over is waited for, up to 4 s, so the reply names the battle rather than an interrupted script);
- `interrupted` (dialogue or a script);
- script hops (the Indigo teleport guy): `travel_to` talks to the hop's own cell from the catalog's `scriptEdges` (`from`, (1,9) there; the logic's adjacency drops it) and answers yes;
- `scene_loop`: the same scene keeps sending you back (Route 32's "Wait up!" before ROUTE32_OPEN): a story step is missing;
- `time_budget`;
- `hp_low` (the HP guard; `hp_guard` as in `walk_to`);
- when a hop's walk failed, the walk's own reason: `timeout`, `no_path` (with a note when the logic thought it reachable: an unmodelled NPC or scene object is in the way), `blocked`, `mat_did_not_fire`, `edge_refused`. The reply also has `hop_failed: true`, `step` and `walk`;
- `needs` (a requirement you don't hold);
- `hop_failed` or `unexpected_map`;
- `manual_step` (an elevator or script ride);
- `no_route`;
- `max_hops`.

Warnings are kept short: one per map and edge kind ("and N more like it on this map"), "already cut off" only once you have a Pokémon, the Route 43 Gate toll only while its shakedown scene is armed (scene 0; paying sets 1) and only for an arrival facing up or down (`Route43GateRocketTakeoverScript` reads `VAR_FACING`; any other facing sets scene 1 with no charge). The facing is the hop's carpet direction, else the direction from a floor cell beside the door, and down for a door that forces a step off it (the gate's north doors), and a `travel_to` doesn't repeat a warning an earlier `travel_to` showed this session (`route_to` always gives the full list; `checkpoint_load` resets). `hops_done` lists each hop with its door and any encounters run from. Elevator hops are ridden (`ride_elevator`). `money_change` is the net change over the trip, and each scene that moved money carries its own `money_change` (the Route 43 Gate toll is −1000). A scene that takes over on the way and asks nothing (Route 32's "Wait up!") is read out and the trip goes on (`auto_scenes`, default true; listed in `scenes`). A scene that asks a question stops it with `choice`, and the same scene firing a third time stops it with `scene_loop`. `warn` collects the plans' one-way warnings. "already cut off" counts grants you can still pick up from where you stand (Burned Tower B1F before the beasts: their scene opens the ladder). A person the logic lists as a talk blocker (`catalog.talkBlockers` via `Manual.talkBlockers`: Eusine at Burned Tower B1F (10,12)) and who stands in the walk's way (`blocked_by_npc` on his cell) is talked to once and the trip goes on (`talked`); a person in the way is never reported as a boulder puzzle. A goal cell holding a hidden item (`bg_event` kind 7, `A.hiddenItemAt`: Cerulean Gym's MACHINE_PART at (3,8)) is reached by facing it from next door and pressing A (`hidden_item: {x, y, found, pages}`).

### `teach`

```json
{"cmd":"teach","item":"HM_WHIRLPOOL","slot":2,"forget":"HARDEN"}
→ {..brief.., "ok":true, "learned":"WHIRLPOOL", "moves":["SURF","ICY_WIND","VICEGRIP","WHIRLPOOL"], "pages":[...]}
```

It takes the PACK's teach path (`PackMenu:openTeachParty`'s choose arm): the species' TM/HM list, "already knows", then `Game2:learnMoveOn`. When the Pokémon knows four moves, `forget` (a move slot 1–4 or a move name) is required. The flow answers yes to "delete an older move?" and picks, in the forget list (`src/ui/gen2/MoveDeleter.lua`), the row holding that move by id (its own `finish(index)`, A on that row), never by position; with no such row it backs out and refuses. The reply's `forgot` names the move that went; if it isn't the one asked for, `ok` is false with `problem`. HM moves can't be dropped. (A stall press in `advance_dialogue` used to land on the list's first row: a screen over the text box is now handed back as `screen`, never pressed.) A TM is used up and HAPPINESS LEARNMOVE applied; an HM is kept.

In battle, `learn` on `fight`, `battle_continue`, `switch` and `grind` answers a level-up's full-moveset question as `level_to_cap` does (see `fight`): `{MOVE: slot or "no"}`, `"no"`, a slot or a list; with none it stops at the question (`stopped: "choice"`). The MCP schema is `level_to_cap`'s (an enum for `"no"` and `"1"`–`"4"`, because a JSON Schema `const` trips some clients).

### `ride_elevator`

```json
{"cmd":"ride_elevator","floor":"5F"}
→ {..brief.., "ok":true, "reason":"warped", "map":"GOLDENROD_DEPT_STORE_5F", "floor":"5F", "floors":[...]}
```

Inside a department-store elevator car, it does the whole ride:

1. Opens the panel (bg_event (3,0) in both cars) unless the menu is up.
2. Picks the row by floor name or map id. The menu is `src/ui/gen2/ElevatorMenu.lua`; the index is set and A pressed.
3. Reads the ride.
4. Walks out of the car door (1,3), whose return warp the ride pointed at the floor.

While the panel is open, `state.screen` shows `kind: "elevator"` and `floors: [{ index, floor, map, here }]`. `travel_to` rides by itself when its plan has an `elevator` hop.

### `solve_puzzle`

```json
{"cmd":"solve_puzzle"}
→ {..brief.., "ok":true, "solved":true, "presses":143, "map":"RUINS_OF_ALPH_INNER_CHAMBER", "pages":["There is a strange presence here…"]}
```

**Ilex Forest's Farfetch'd** (no x, y, on ILEX_FOREST, until HM01 is in hand): `IlexForest.asm` keeps it at one of ten spots (`wFarfetchdPosition`, told apart by the bird's cell) and moves it by the way the *player* faces when talking (`.CryAndCheckFacing` reads `VAR_FACING`). `P.herdFarfetchd` talks to it from a side that moves it one spot nearer home each time (spot 1 any side; 2 from above; 3 from the right; 4 from below; 5 from the right; 6 not from the left; 7 from below or the left; 8 from above; 9 from the right or below: `talk_to`'s facing filter), runs from wild battles on the way (`on_encounter`, default `run`), and once `EVENT_HERDED_FARFETCHD` is set talks to the charcoal master at (5,28) for HM01. Returns `herded`, `got_hm01` and `talks` (`{at, spot, from}`); a battle that stops a walk returns `reason: "battle"`, and a second call goes on from the bird's spot. Live from `j303-26` teleported into the forest: spots 1 → 2 → 8 → 9 → home and HM01 in one call, wild battles on the way run from (before that default, a wild Beedrill stopped the walk once); it took ~14 calls by hand in johto 202.

**Strength boulders**, on any map, with real walks and pushes (it uses STRENGTH first):

- `{"cmd":"solve_puzzle","x":3,"y":11}` with boulders on the map is a **path** puzzle: push until (x, y) can be walked to (Cianwood Gym's row, Union Cave B1F's (7,10), Mt. Mortar). The target may be a ladder or a door. If it is already reachable it says so (`note: "already reachable"`).
- With no x, y it is a **hole** puzzle: push each boulder whose event flag is unset down its own hole. The hole comes from the logic (`Manual.boulders(world, map)` → `hole`, the stone table: Ice Path B1F's boulder n only drops through hole n; any other pit is a wall to it). On Blackthorn Gym 1F it travels up to 2F first.

The search is `tools/bridge/sokoban.lua`, breadth-first over pushes (state: boulder cells plus the player's reachable area). The player walks by the planner's own rules (`A.moveFrom`: step permissions, ledges, ice, water with SURF; people block), a boulder moves on plain floor only, and pushes are made from land. Hole puzzles go a boulder at a time: first each flagged boulder alone with the others left where they are, then any one drop with all free, then the whole board. Each push is checked, the "fell through" scene is read, and it re-solves after each drop or surprise. When a trainer or wild battle stops a walk it returns `reason: "trainer"` or `"battle"`: fight or run, then call `solve_puzzle` again. When no push sequence exists from here, `unsolved` lists the boulders left with `hole` and `sides_reachable` (0: you can't get next to it from here; the note says to come in by another entrance). Live: Blackthorn 18 pushes, Ice Path B1F 13 (all four flags set), Cianwood Gym 2, Union Cave B1F 4. The logic models the hole pushes as key areas granting `BLACKTHORN_BOULDER_n` / `ICE_PATH_BOULDER_n` (done = `EVENT_BOULDER_IN_BLACKTHORN_GYM_n` / `EVENT_BOULDER_IN_ICE_PATH_n`); path puzzles have no done flag (they reset when the map reloads).

In GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES it does the switch puzzle instead. Switches 1–3 are at (16,1), (10,1) and (2,1). It turns any that are on off, then flips 3 → 2 → 1 (answering yes), which opens doors 3, 5, 8, 9 and 11, the warehouse path. From the warehouse side (the Route 38 door at (22,11)) the switches are behind the shutters: it flips the emergency switch (bg_event (20,11), faced up from (20,12); logic key area `UG_EMERGENCY_SWITCH`) instead, which opens shutters 3, 5, 6, 8, 9, 11 in one go, but only while `EVENT_EMERGENCY_SWITCH` is clear, since a second flip closes every shutter (`reason: "emergency_switch_used"` if it was already flipped and the path is still shut). `flips` lists only presses that really changed their `EVENT_SWITCH_n`; a switch that can't be reached stops it with `reason: "switch_unreachable"`, `failed` and a `note`. It returns `flips`, `doors_open` (1–11) and `emergency_switch` (`flipped`, `already_used`, `unreachable`). Route planning counts the puzzle as done when `Manual.solved` says so; while the logic has no such function, it counts it done when those five `EVENT_DOOR_n_OPEN` flags are set, so a solved puzzle no longer stops `travel_to`.

A testing aid that plays the real UI. If no puzzle is open, it talks to the panel at `x, y` (default (3, 2) in a `RUINS_OF_ALPH_*_CHAMBER`). Then it moves each panel to its solved cell through `src/ui/gen2/UnownPuzzle.lua`'s own inputs: cursor presses along `UnownPuzzle.moveCursor`, and A to pick up and put down. It parks a stray panel on a free ring cell first, presses A on the solved fanfare, and reads the text after. After a solve the game itself drops the player into the Inner Chamber. While the puzzle is open, `state.screen` shows `kind: "unown_puzzle"`, `grid` (6 rows of 6, 0 = empty), `cursor`, `cursor_cell`, `holding`, `held` and `solved`.

### `grind`

```json
{"cmd":"grind","until_level":12}
{"cmd":"grind","battles":2}
→ {..brief.., "reason":"battles_done", "battles":[{"species":"HOOTHOOT","level":2,"wild":true,"turns":3,"outcome":"win"}, ...],
   "heals":0, "level_before":6, "level_after":7, "level_band":{"center":4,"min":2,"max":6}}
```

It walks back and forth between two neighbouring encounter cells you can reach from where you stand (`A.reachable`). That includes surfing encounter water when the party can SURF: Route 42's west and middle sections have only ponds. When no damaging move has PP left it heals (or stops with `pp_empty`). `battles` goes up to 500, and `max_frames` (default 600000) is the frame budget for the whole grind. Encounter cells are grass, any floor in a cave or dungeon, or encounter water (`A.encounterCells`); with none here it travels to the nearest wild area. Each wild battle is a `fight` repeat; when your Pokémon drops under `flee_below` % (default 25), the next hit could faint it, or nothing it has can hurt the enemy, it runs (with the walk's run guard), and the battle's `outcome` says why: `ran (low HP)`, `ran (its next hit could faint you)`, `ran (nothing can hurt it)`. Selfdestruct, Explosion and OHKO moves don't count as attacks with PP left, so a lead with only those left heals (or stops `pp_empty`) instead of stopping `battle_needs_you`. When the lead drops under `heal_below` % (default 35) it runs `heal({go:true})` and comes back, or with `heal: false` it stops with `hp_low`; when that heal won't go (`trainers_on_way`, `no_return`) it stops with `hp_low` (or `pp_empty`) and `heal` (`{reason, note, trainers}`) says why. With the mod's level cap on, it ends with `at_cap` (before travelling or fighting) once every party Pokémon but Eggs is at the cap. Other `reason`s: `level_reached`, `battles_done`, `pp_empty`, `lost`, `no_area`, `max_frames`, `battle_needs_you`, `time_budget`, `stuck` (a script won't let go after 6 tries), and `choice` / `screen` when something asks a question with no safe answer (`dialogue`, `screen` say what). Text on the way (an Egg hatching, a phone call) is read with `advance_dialogue`'s safe defaults (no nickname), so it never waits on a prompt. Under level scaling, trainers give most of the EXP; see `route_to` `trainers_left`.

### `pace`

```json
{"cmd":"pace","species":["MACHOP","ABRA"],"encounters":30}
→ {..brief.., "reason":"battle", "ok":true, "encounters":[{"species":"GEODUDE","level":24}, {"species":"MACHOP","level":25}], "battle":{...}}
```

Walks back and forth between two neighbouring encounter cells you can reach on this map (`grind`'s pair) until a wild battle starts, and stops in it without fighting: for catching. With `species` (a name or a list) it runs from any other species (with the walk's run guard; `guard_switch` on the encounter) and keeps pacing, up to `encounters` battles (default 20 with `species`, else 1). Under level scaling wild species are the scaled ones: the mod rolls a level in the band and fits the species to it (`Scaling.fitSpecies`: it evolves while one level-up evolution is due). So `species` also matches the forms a wanted species takes in the band now (`A.levelBand`), and the reply says so (`scaled: {MAGNEMITE: ["MAGNETON"]}` and a `note`): on Route 38 at 6 badges every Magnemite is a Magneton L35–37, and `pace({species: "MAGNEMITE"})` ran from four of them (johto 606). Catching one gets the evolved form; the base form can't appear at that band. Asking for the evolved form (`MAGNETON`) paces the cells whose table lists a species that grows into it. With scaling off only the species named match. With `species`, it paces only the cells whose encounter table lists one of them (`P.encounterKinds` over `data.gen2Encounters`: `grass`, per time of day, which covers cave floors, or `water` for surfing; `cells` says which): on Route 27 with SURF usable it used to walk the water for a grass Dodrio and run 20 Tentacruel (johto 303). A species neither table lists on this map paces any cell; one only on the water without SURF is `no_area` with a `note`. Running from another species costs a hit each time the run fails (a run is sure only when your lead is at least as fast, `Battle:runRollVanilla`; otherwise try k succeeds with (speed × 32 / (enemy speed / 4) + 30k) / 256). So when the run isn't sure and a move knocks the wild Pokémon out in one hit at the lowest damage roll, it fights instead if that costs fewer expected hits (`P.koInsteadOfRun`): none when the move goes first (priority, Quick Attack), one when it goes second, plus its miss chance, against the run's chance of failing each try. The encounter then has `knocked_out` (`{move, hits, run_hits, done}`); a knock-out that misses falls back to running. Johto 505's Pidgeotto went 69 → 4 HP on failed runs before a Machop showed. Before each walk it stops with `hp_low` when the lead (the first Pokémon able to battle) is under `heal_below` % of its max HP (default 25, 0 = off; `hp_low: {slot, name, hp, max_hp, below, advice}`), as `grind`'s flee line: failed runs let wild Pokémon hit, and 25 Ilex Forest encounters left a Graveler at 1/48. `reason`: `battle`, `encounters_done` (still in the last battle), `hp_low` (that line, or a poisoned Pokémon at `hp_guard`, default 5), `trainer`, `no_area`, `lost_area`, `battle_needs_you` (a run failed or the guard stopped it: `run`, `note`), `choice` / `screen`, `stuck`, `time_budget`.

### `swap_party`

```json
{"cmd":"swap_party","a":1,"b":3}
→ {..brief.., "ok":true, "party_before":["FERALIGATR L35 69/111", ...], "party":["JUMPLUFF L35 103/103", ...]}
```

Reorders the party outside battle through the real menus: START, the POKéMON row (`StartMenu.items[].value == "pokemon"`, set on the list after its fade-in), slot `a`, the submenu's SWITCH row (`PartyMenu:beginSwitch`), slot `b` (`finishSwitch`), then B until no menu is left. `ok` compares the two Pokémon tables before and after; when they did not swap it is false with a `note`. Live on `j4242s-24` three swaps in a row each took one call (the `press` way cost about 27 calls in the full 4242 run).

### `debug_party`

Dev/test only, like `debug_teleport`: `{"cmd":"debug_party","slot":1,"hp":8,"status":"poison","pp":[0]}` sets a party Pokémon's HP, status (`none` clears it) and PP (a number for every move, or a list per slot) to set up a test. `"hatch": true` makes the Egg in `slot` hatch on the next step (one egg cycle left, the step counter one short of `Breeding.EGG_STEP_PHASE`).

### `debug_give`

Dev/test only: `{"cmd":"debug_give","items":{"HM_SURF":1},"badges":["FOG"]}` sets bag counts (0 removes) and adds badges (`save.player.badges`), to build a fixture such as an HM without a learner. Never part of a proof run.

### `debug_exports`

Dev/test only: `{"cmd":"debug_exports","set":{"levelCap":17,"levelCapOn":true,"markers":[{"x":9,"y":1,"kind":"quest","label":"test"}]}}` sets keys on the mod's exports table (`null` removes one), to try the bridge's handling of a mod feature before the mod publishes it. The mod may overwrite them.

### `black_out`

Leave a pocket whose only way out is a whiteout (`route_to` `hint: "blackout_only"`). It walks this map's encounter cells (as `grind`), or with none talks to an unbeaten trainer you can walk up to, and loses each battle without attacking: a damage-free status move with PP (not poison, burn, Leech Seed, healing, Protect or anything that ends the battle), else a switch to another healthy Pokémon, else the weakest damaging move. It goes on until the whole party has fainted and the whiteout lands at the next respawn. Trainers are found through `A.reachable` (which slides on ice like the player), by stepping into their sight or up to them: Mahogany Gym's trainers stand on ice. Reasons: `blacked_out` (with `landed`), `no_way_to_lose` (no reachable wild cells or trainer here; `route_to`'s `blackout_map` / `blackout_hops` names the nearest wild area you can walk to now: from `j4242s-24`, Slowpoke Well B1F, 2 hops), `trainer_would_not_battle`, `time_budget` (call again), `not_yet` (no whiteout after 4,000 rounds of walking and battles: call again; this was the undocumented `gave_up`). It is ordinary play (a whiteout costs money, as always). Live on Route 43 with two L16s against scaled wilds: 9 battles, 103 turns, about 48 s at speed 10, one call (the run log counted about 25 calls by hand).

### `level_to_cap`

With the cap on and the mod's level-cap candy in the bag (`exports.levelCapItem`, else the bag item whose id contains `SUPER_RARE_CANDY`), uses it (`use_item`, on the first Pokémon under the cap when it asks for a target) until nobody but Eggs is under the cap or a use changes nothing. Level-up prompts on the way are played through (`P.playThroughLevelUps`); a prompt or evolution left open (by the last use, or by an earlier call that stopped on a question) is answered from this call's `learn` first, even when everyone is already at the cap, so a follow-up call is never refused as `busy`. The reply's `text` has each page once and names evolutions ("X is evolving into Y", "X evolved into Y!", "X stopped evolving."). A new move with a free slot is learned by the game itself (`LearnMove` asks nothing). When the four slots are full, `learn` decides, and Gen 2 has no move relearner, so the default no longer declines: with no `learn` it **stops** at "delete an older move to make room for X?" with `stopped: "choice"`, `learning` (the move id), `mon` (`{slot, name, moves}`) and a `note`, and leaves the question open; call `level_to_cap` again with `learn: {"EARTHQUAKE": 1}` (drop slot 1) or `{"EARTHQUAKE": "no"}` and it answers that question and carries on. A table answers by the move being learned; its keys are move ids or the names the game prints, matched against the game's move table (`PSYCHIC_M` and `PSYCHIC` are one move), a key that is no move rejects the call before any candy is used (`bad_request` naming it: a typo used to decline Psychic silently), and a move it doesn't name stops the call as above. `learn: "no"` declines every new move on purpose; `learn: 1-4` answers the first prompt only (dropping that slot) and a second prompt stops the call; a list (`[2, "no"]`) answers prompts in order and stops when it runs out. `ok` is false while a question is open. The MCP schema also takes `"No"`, `false` and a table sent as a JSON string, which some clients send for this union-typed argument. One candy use can level the whole party, so one call may see several prompts (live from `j4242r-10`: Synthesis, Foresight, Selfdestruct, then Graveler's evolution). Returns `uses`, `below_cap`, `ok`, `text`. Live from `j4242-03-glacierbadge` with `learn: 2`: Chikorita 9 → 16 learned Reflect, dropped Growl for PoisonPowder and evolved into Bayleef in one call. `use_item` outside battle reports `levels` (`{slot, from, to}`) and `level_cap`; a key item is not used up (`used: 0`); a Rare Candy from `use_item` with no `learn` stops at a full-moveset question the same way.

### `debug_rng`

Dev/test only: `{"cmd":"debug_rng","n":200000,"move":"STOMP"}` draws `n` bytes from the battle RNG and compares them with the game data's thresholds. In normal play `BattleState` gives the battle no `random`, so `Battle` rolls `love.math.random(n) - 1` (the cart's BattleRandom range); a secondary effect lands when the byte is under the move's `effectChanceRaw` (Stomp: 76, 29.7%), a critical hit when it is under `criticalChances[0]` (17, 6.6%). The RNG state is put back afterwards.

Live (2026-11-29): 200,000 draws gave 29.8% under 76 and 6.70% under 17, mean byte 127.4. Fourteen Whitney battles from `j4242r-09` (one session, `fight` with the default move) logged 120 Miltank Stomps: 8 critical hits (6.7%) and 27 flinches in 85 turns where Miltank moved first (31.8%). The engine matches Gen 2; the run's 11/16 flinches and 5 crits in 22 were luck. Thunder Wave's "didn't affect" is the cart too: `Battle:primaryStatusRefusal` (`src/battle/gen2/CrystalRules.lua`, effect_commands.asm:3571/5831) returns DidntAffect1Text when the target already has another major status, or when the ENEMY's status move takes the cart's AI failure roll (`AI_FAIL_STATUSES`, `aiRandomFail`: in a non-link battle an enemy status move fails about a quarter of the time). Only a Ground type gets "doesn't affect" (a type refusal), and an outright accuracy miss prints "attack missed".

**RNG and checkpoints.** The save holds no RNG state, and `checkpoint_load` doesn't touch `love.math`: the stream carries on across loads, so two loads of one checkpoint read different states (`rng_state`), and identical inputs after a load do not replay (the second restart's Dratini paralysed on turn 1 on a replay). Nothing replays a sequence on purpose.

### `debug_map`

Dev aid: the current map as text rows, one character a cell: `@` you, `.` floor, `~` water, `#` wall, `W` warp, `B` boulder, `N` person, `?` anything else (its collision byte in `other`).

### `grant_audit`

Dev aid: `{grants, unmapped}`. `grants` is one row per grant the logic's key areas give (`grant`, `key_area`, `read_as`: the flag, badge, item or manual step the bridge reads it from); `unmapped` lists the ones it can't read. Live with logic 2026-11-29.5: `unmapped: []`.

### `league_next`

In the Indigo Plateau, from the Pokemon Center 1F on: walk through the Elite Four rooms (WILLS, KOGAS, BRUNOS, KARENS, LANCES; beaten by `EVENT_BEAT_ELITE_4_*` / `EVENT_BEAT_CHAMPION_LANCE`) to the first member not beaten, and talk to them. Each room's walk-up scene (Lance's room walks you to him and he speaks) is let finish first, and a talk the scene cut short is retried. `reason` is `battle` (the battle started; fight it), `champion` (Lance is beaten too: the league is done), `choice`, `entry_failed`, `exit_failed` or `stopped`; `league` lists `{room, beaten}`. Rooms already beaten are walked through to their far door.

### `pc_deposit`, `pc_withdraw`, `pc_box`

At a Pokemon Center (any map with a nurse) or in your bedroom: `{"cmd":"pc_deposit","slot":2}`, `{"cmd":"pc_withdraw","slot":1,"box":1}`, `{"cmd":"pc_box"}`. They call `src.core.gen2.Boxes` (`canDeposit`/`deposit`, `canWithdraw`/`withdraw`) on the save directly, with the PC's own refusals (your last healthy Pokémon, a full box or party, mail), rather than driving Bill's PC menus. `box` defaults to the current box.

### `debug_screen`

Dev aid: the plain fields (numbers, strings, booleans, one level of tables) of a stack state, `depth` 0 = top. It's for working out what a new screen waits for.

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

**Engine leak stopgap.** Changeblocks (the switch room's shutters, Blackthorn's bridges) and object spawns from this session used to survive `continueGame` into another save. `A.checkpointLoad` now runs `World:restoreBlocks` and `World:restoreObjectSpawns` first (each in `pcall`). Live: after solving the switch room from `j12345d-06`, loading `j4242-10` had the shutters closed again (emergency switch flipped, `flips: []`).

**Hall of Fame.** The ceremony and the credits keep the game busy until it returns to the title. `HallOfFame.induct` has already saved the game itself (`spawnAfterChampion = SPAWN_LANCE`) before the ceremony screen goes up, so `checkpoint_save` while `HallOfFame` or `Credits` is on the stack writes that same save without `force` (`hall_of_fame: true`); it loads, like CONTINUE after the credits, at New Bark Town. In the Hall of Fame room before the ceremony it reads Oak's lines up to it first.

Strength boulders aren't part of the engine's save either (only object visibility is), so a reload puts every boulder back at its start. The bridge records the current map's moved boulders (start cell and cell now) in the checkpoint (`bridgeBoulders`) and moves them back after `checkpoint_load` (`NPC:placeAt`); the reply says `boulders_restored`. Only the map you saved on is kept; boulders on other maps reset when you enter them, as in the game. Checkpoints saved before this have nothing to restore.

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

The `seed` mod option is read from `loader.modOptions.map_randomizer.seed` and shown as `option_seed`. The engine runs mod entry chunks inside `Game:load`, before it loads the driver, so the driver is too late to set an option. `run.sh --seed N` therefore writes `modOptions.map_randomizer.seed = N` into the identity's `options.lua` before launch (`preset.lua`). `--mods on|off` writes `modsByVersion.<version>.map_randomizer` the same way (default `on`; `--mods keep` leaves it), `--scope` the `scope` option, and `--option key=value` (repeatable) any mod option: `scaling`, `level_cap`, `npc_markers`, `hm_free` or whatever the mod adds; `true`/`false` become booleans and integers numbers. The MCP `launch_game({options: {...}})` passes them through.

These presets are per launch. `preset.lua apply` records every value it replaces (or that was absent) in `options.lua.bridge-restore-<port>` next to `options.lua`, with the game's pid (`run.sh`'s `$$`, which `exec love` keeps). `run.sh --restore --port N` (which `stop_game` runs once the game has exited, and a failed launch too) puts them back and deletes the record, skipping any value someone changed since. Every launch first restores records whose pid is gone, so a crash is cleaned up by the next launch. A launch never leaves `options.lua` changed. Live: a `kill -9` with `level_cap=on` was put back to `off` by the next `run.sh`.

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
| `BattleState:{chooseMenu, chooseMove, useItem}` and the fields `phase, message, typedText, typer, anim, hpAnim, slideFrame, winSliding, trainerSlide, backpicSlide, faintSlide, captureFade, waitSfx, messageDelay, messageTimer, pendingLearn, forgetIndex`; yes/no index fields `nicknameIndex, shiftIndex, nextMonIndex, forgetChoice`; `BattleAnimView.SLIDE_FRAMES` | `src/ui/gen2/BattleState.lua` | battle commands, `waiting_for` |
| `Battle.outcome` (`win, lose, run, caught, fled, draw`) | `src/battle/gen2/Battle.lua` | battle `outcome` |
| `PartyMenu.{onChoose, onCancel, party, prompt, index, itemResult, submenu}`; `prompt` holds the string key (`WhichPKMNString` on the forced list) | `src/ui/gen2/PartyMenu.lua` | switch, item targets, forced switch (`on_faint: "stop"`) |
| `EvolutionAnim.phase` | `src/ui/gen2/EvolutionAnim.lua` | evolution waits |
| `World:flyPoints`, `World.landmarks.spawns`, `World:useFieldMove("FLY")` / `runQueuedFieldMove`, the Pokegear fly picker's `fly` rows and `flyIndex` (`Pokegear:updateFlyMap`), `FieldMoves.flyFromMenu` (ROUTE/TOWN only) | `src/world/gen2/World.lua`, `src/ui/gen2/Pokegear.lua`, `src/world/gen2/FieldMoves.lua` | Fly in plans and `travel_to` (`A.canFly`, `A.flyPoints`, `A.startFly`, `A.flyPicker`) |
| the `Gen2BattleTransition` screen (`src.ui.gen2.BattleTransition`) | `src/world/gen2/World.lua` `pushBattleTransition` | encounter detection |
| `MartMenu.{phase, entries, index, qty, qtyMax, qtyItem, message, confirm, topIndex, martType}` | `src/ui/gen2/MartMenu.lua` | `buy`, mart `screen` |
| `PackMenu.rows`, `PackMenu:pocket()`; `InitClock:pageText()/display()` | `src/ui/gen2/PackMenu.lua`, `InitClock.lua` | readable `screen` |
| `TextBox:sfxHeld()` / `sfxWait`; `World.waitButton`, `World.pokePicName` | `src/render/TextBox.lua`, `src/world/gen2/World.lua` | jingle and picture waits |
| `Game2:usePartyItem` | `src/core/Game2.lua` | `use_item` outside battle |
| `world.npcs[].def.{trainer, sight, movement, sprite}`, `World:trainerBeaten`, `Trainers.lookup`, `NPC.MOVE`; `data.trainers` | `src/world/gen2/World.lua`, `Trainers.lua`, `Npc.lua` | `nearby_trainers`, route trainer warnings, nurse/clerk lookup |
| `Permissions.isCounter` | `src/world/gen2/Permissions.lua` | `talk_to` across counters |
| `game.data.{gen2Maps, gen2Tilesets, pokemon, gen2Encounters}`, `save.modData.map_randomizer.{inputSeed, scope}`, mod `exports.{layout, scope, status, levelFor}` | `src/core/Game2.lua`, the mod | `route_to`, `level_band` |
| `mod/logic/` (`seed`, `world`, `logic`, `req`, `collision`, `manual`) and the catalog's grant names | this repo | `route_to` (and the `STORY` flag map in `route.lua`) |
| `mod/logic/scaling.lua` `Scaling.preview / party / GYM_LEADERS / BADGE_FLAGS`, mod `exports.scaling.on` | this repo | scaled trainer levels |
| `UnownPuzzle.{pieces, cursor, holding, held, solved, waiting, puzzle}`, `UnownPuzzle.moveCursor`, `UnownPuzzle.SOLVED` | `src/ui/gen2/UnownPuzzle.lua` | puzzle `screen`, `solve_puzzle` |
| `World:partyMoveUser`, `World:useFieldMove` (queued; its text opens a few frames later), `FieldMoves.hasBadge/BADGE`, `Permissions.isWater`, `World.playerState` | `src/world/gen2/World.lua`, `FieldMoves.lua` | surfing, STRENGTH |
| `Game2:learnMoveOn`, `Game2:consumeItem`, species `tmhm`, item `teaches`, `MoveDeleter.row` | `src/core/Game2.lua`, `src/ui/gen2/MoveDeleter.lua` | `teach` |
| boulder objects (`SPRITE_BOULDER`, `eventFlag`, `def.x/def.y` start cell, `cellX/cellY`, `NPC:placeAt`), pit collision 0x60/0x68 | map objects, `Permissions`, `src/world/gen2/Npc.lua` | boulder `solve_puzzle`, checkpoint boulders |
| `mod/logic/manual.lua` `Manual.boulders(world, map)` (`kind` hole/path, `hole`, `done`); `catalog.pocketMaps` | this repo | boulder holes, `manual_step` on boulder maps, pocket-room exits |
| `ScriptMenu` (`items`, `finish(index)`) | `src/ui/gen2/ScriptMenu.lua`, `World:openScriptMenu` | `menu`, script-menu `answers` |
| `EggHatchAnim` (timed, no input); `Breeding.{isEgg, EGG_STEP_PHASE, STEP_CYCLE}`, `mon.eggSteps`, `save.stepCount` | `src/ui/gen2/EggHatchAnim.lua`, `src/core/gen2/Breeding.lua` | hatch waits, `debug_party` `hatch` |
| `Boxes.{canDeposit, deposit, canWithdraw, withdraw}`, `save.currentBox` | `src/core/gen2/Boxes.lua` | `pc_*` |
| `Battle.{enemyIndex, playerIndex}` | `src/battle/gen2/Battle.lua` | `enemy_slot`, `enemy_switched` |
| `MoveDeleter.{list, finish(index)}` | `src/ui/gen2/MoveDeleter.lua` | `teach` forget by move id |
| the `HallOfFame` / `Credits` screens, `save.spawnAfterChampion`, `World:hallOfFame` (induct saves first) | `src/world/gen2/World.lua`, `src/core/gen2/HallOfFame.lua` | Hall of Fame checkpoints |
| mod `exports.{levelCap, levelCapOn, levelCapItem, markers}` (assumed shapes, see `state`) | the mod | `level_cap`, `at_cap`, `level_to_cap`, `markers` |
| mod `exports.completed`; `Completion.evaluate(getFlag, scope, stored)` | the mod, `mod/logic/completion.lua` | sticky `progress` |
| `mod/logic/ice.lua` `Ice.route`, catalog `BLACKTHORN_BOULDER_n` / `ICE_PATH_BOULDER_n` key areas | this repo | ice walks, boulder planning |
| `vm.curPhoneCaller` (the call script), the `CallerBox` screen | `src/world/gen2/World.lua` `receivePhoneCall`, `src/ui/gen2/CallerBox.lua` | phone calls |
| `ElevatorMenu.{floors, floorNames, index, origin}`, `ElevatorMenu.floorName`; the cars' panel (3,0) and door (1,3) | `src/ui/gen2/ElevatorMenu.lua`, `World:openElevator` | `ride_elevator`, elevator `screen` |
| `EVENT_SWITCH_1..3`, `EVENT_DOOR_1..11_OPEN`, switch panels (16,1) (10,1) (2,1) | GoldenrodUndergroundSwitchRoomEntrances.asm | switch `solve_puzzle`, the solved check |
| `BattleState:cancelMove`, the `refuse-move` phase | `src/ui/gen2/BattleState.lua` | 0 PP fallback |
| mod `exports.{safeCenters, lastWhiteout, layoutSource, logicVersion, layoutWarning}`; `Manual.solved` (optional) | the mod | heal respawn warning, `seed`, puzzle solved |
| `Events:objectVisible`, `map.def.coordEvents`, object `eventFlag` | `src/world/gen2/Events.lua`, `Map.lua` | `trainers_left`, scene avoidance |
| the heal-point list (nurses, Elm's machine (2,1), the Route 26 heal house (2,3)), from a scan of `scripts.lua` for `special HealParty` | the cart's map scripts | `heal`, `nearest: "HEAL"`, one-way warnings |
| `Permissions.isEncounterCollision`, `map.def.environment` | `src/world/gen2/Permissions.lua`, `Map.lua` | `grind` |
| party `status` values `poison` / `toxic` | `src/battle/gen2/Battle.lua` | the HP guard |

## Traps

- **The require guard blocks `require("socket")` in a driver.** `src/mods/Loader.lua` treats any chunk whose source path isn't under the engine's `src/` as a mod, and mods need the `network` manifest permission for `socket`. The adapter takes luasocket from `package.loaded` after `require("src.link.Net")` (engine code, allowed) has loaded it.
- **Screens that draw their own text are only partly readable.** `dialogue` reads `TextBox` only. `screen` reads what a screen exposes (`pageText`, `display`, `rows`/`entries`): the clock setter, marts, the PACK. Anything else reports its module name and cursor; take a `screenshot` to see it.
- **Jingles run on the wall clock.** A "received X" page holds until its sound ends in real time (`TextBox:sfxHeld`), so at `--speed 10` it holds about 1,800 frames. `advance_dialogue` waits on the wall clock there.
- **A YES/NO box stays up 15 frames after the answer.** `ChoiceBox` holds before popping; reading it again in that window looks like a second question. `advance_dialogue` waits for the box to go.
- **A catalog change reshuffles existing seeds.** The layout is a function of the logic's catalog as well as the seed. A save keeps its seed, not its layout, so checkpoints taken under an older catalog play a different door layout. Tests should not hard-code doors (the play smoke picks its targets with `route_to`).
- **The logic ignores standing objects.** For example, Route 30's battle demo (`EVENT_ROUTE_30_BATTLE`, objects at (5,24)–(5,26)) seals the only west corridor. `route_to` may then plan a hop that `walk_to` can't make; `travel_to` reports `no_path` with a note.
- **The starter's picture is not a screen.** It is a world `waitbutton` under `pokepic` with nothing on the stack and no text box; `brief.picture` shows it.
- **A reload resets Strength boulders.** The engine save keeps object visibility, not positions; the bridge keeps the saved map's moved boulders itself (see checkpoints).
- **A stone table matches one boulder to one hole.** On Ice Path B1F a boulder pushed onto another boulder's hole doesn't fall and blocks it, so a greedy any-pit search strands boulder 1. The solver takes each boulder's hole from `Manual.boulders`.
- **CPU-bound searches starve the budget.** The driver can only check the wall clock when it yields; a long Lua search inside one frame froze the game for minutes before the boulder search learned to yield every 100 positions.
- **The logic thinks Route 32's (19,8) is open.** The Cooltrainer there (`SPRITE_COOLTRAINER_M`, always present) and the coord scene at (18,8) seal the southbound passage until ROUTE32_OPEN; the bridge's ROUTE32_OPEN flag (`EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE`) is right, and a walk there is turned back by the scene (`scene_loop` in `travel_to`).
- **Stairs walk you one cell.** After a warp the engine steps the player off the stairs a few frames after the map load. `walk_to` waits for 12 calm frames before it reports.
- **The game clock is 10 AM at the new game, not host time.** Under a driver the boot cinema (and Oak's clock setter) is skipped, so `Game2.anchorNewGameClock` stores InitClock's default 10:00 as an offset from the host clock (`save.rtc.startMinute`, `src/core/gen2/Clock.lua`). A game begun at 23:49 host time keeps +611 minutes for good: the full 4242 run saw day at 00:23 host time, and night-only species were out of reach. The bridge never sets the clock. `POKEPORT_GOLD_HOUR` pins the hour instead.
