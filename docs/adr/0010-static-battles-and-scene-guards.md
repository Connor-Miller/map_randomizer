# 0010 — Static battles scale with the badges held; two early scenes wait

Date: 2026-11-29 · Status: accepted

## Context

- **The johto-12345 run was blocked by a static battle.** In segment 2 the
  route came down the Tin Tower 2F stairs into Tin Tower 1F. The map's
  scene 0 started the cart's Suicune battle at Lv 40 against a Lv 13
  Cyndaquil. The battle cannot be run from (`BATTLETYPE_SUICUNE`,
  `TryToRunAwayFromBattle`). A loss ends the script at `reloadmapafterbattle`:
  the `setevent`s run but `setscene SCENE_TINTOWER1F_NOOP` does not, so the
  battle fires again on every entry. Tin Tower 1F was a hub on that seed's
  route to every gym.
- **ADR 0008 scaled only rolled battles.** Wild rolls go through
  `encounter.roll` and `encounter.fishing`, and trainers through
  `trainer.party`. A script's `loadwildmon` pair goes through no encounter
  hook: `World:startScriptedBattle` builds the mon itself with `Mon.new`.
- **Shuffled doors reach scenes out of story order.** We audited every
  `scene_script` that defers a script and every `coord_event` in pret's maps
  that starts a battle, warps, gives items or arms another map's scene. For
  each we asked at what scene number it fires and what arms it.

## Decision

### Static battles

- **The hook is `script.command`.** The engine passes every script command
  through it (gen2 `Vm` `runList`), with the decoded row as the fourth
  argument. On `loadwildmon` the mod sets the row's level to
  `Scaling.staticLevel(species, badges)`, runs the command, and puts the
  level back. The API 3 boundary writes a changed field into the native row,
  which every run of that script shares, so the level has to be restored.
  `startScriptedBattle` then builds the mon from the scaled pair, so its
  stats and moves follow the new level.
- **The species is kept.** The script and its text are about that species:
  the Red Gyarados, Sudowoodo, Lugia.
- **Legendaries** (Suicune, Lugia, Ho-Oh, Celebi; Raikou and Entei for
  previews) use **the next gym's ace, `GYM_ACES[k + 1]`**. That is curve +5
  at 0 badges and curve +5 to +16 across the curve: a gym leader's fight.
  With 7 badges it is Clair's 40, the vanilla Tin Tower Suicune exactly,
  which is where a vanilla player meets it. At 0 badges it is Lv 9.
- **Other statics** use `CURVE[k] + STATIC_BONUS` (4). That is the median of
  how far vanilla statics sit above the routes around them when a vanilla
  player meets them:

  | Static | Vanilla level | Badges | Above the routes |
  |---|---|---|---|
  | Sudowoodo | 20 | 3 | +5 |
  | Lapras | 20 | 4 | +4 |
  | Electrodes | 23 | 5 | +5 |
  | Exploding traps | 21–23 | 5 | +3 to +5 |

- **Not covered:** Raikou and Entei. They roam: `Roamers.beginBattle` builds
  them with no hook, and `roamer.encountered` is observation only. They flee
  on the first turn and are never forced. Headbutt trees (`Encounter.treeSlot`)
  and Rock Smash rocks (`tempWildMon`) are not covered either.
- **Smallest upstream hook for those:** call `encounter.roll` with
  `kind = "static"` / `"roamer"` / `"tree"` / `"rock"` before the `Mon.new` in
  `World:startScriptedBattle`, `Roamers.beginBattle`, `World:tryHeadbutt` and
  `World:rockMonEncounter`. That would also let the `script.command` wrapper
  go.
- **Data for drivers:**
  - `catalog.staticBattles` rows hold the map, cell, species, vanilla level,
    `forced`, `escape`, the done `flag` and the `requires` flag.
  - `logic/forced.lua` `forMap(world, mapId)` adds the region.
  - `Scaling.preview("static", nil, { row }, badges, pokemon)` gives the
    scaled level.

### Scene audit

| Scene | Risk if reached early | Decision |
|---|---|---|
| Tin Tower 1F scene 0, Suicune | (a) a forced, no-escape battle that repeats on loss, on a hub. (c) It sets `EVENT_FOUGHT_SUICUNE` and the Route 36/42/Cianwood `SAW_SUICUNE` flags, so those sightings and Cianwood's Eusine battle are skipped. Nothing is granted there. It also removes the Wise Trio and the entrance sages, which only opens things. | **Guard:** the scene waits for `EVENT_GOT_CLEAR_BELL`, vanilla's gate (the sages). When it fires, it is scaled. |
| Rainbow Wing | Needs `EVENT_BEAT_ELITE_FOUR` and all three beasts owned (`BeastsCheck`). KO-ing Suicune ends that chance, as in vanilla. | **Logic fix:** the `TIN_TOWER_SUICUNE` key area wrongly granted `RAINBOW_WING` for the Clear Bell. It is removed, so the 1F stairs stay closed in the logic. |
| Radio Tower 5F coord 0,3, fake director (scene 0) | (c) Before the takeover it gives the Basement Key and arms the boss at 16,5. Beating the boss clears the tower and gives the Clear Bell. The 7th badge then restarts the takeover with the boss scene spent, so the Rockets hold Goldenrod for good. | **Guard:** waits for the takeover (`EVENT_RADIO_TOWER_ROCKET_TAKEOVER` clear). |
| Goldenrod Underground rival (scene 0) before Burned Tower | (c) It sets `EVENT_RIVAL_BURNED_TOWER` and arms Burned Tower's rival scene. The rival sprite is hidden, but the coord event still battles and opens the hole: the engine's `beginMovement` skips a missing object. | None. |
| Victory Road, Mt. Moon, Azalea and Burned Tower rivals | (a) Trainer battles, scaled by `trainer.party`. A loss whiteouts to the last Center (ADR 0009), and the scene stays armed. Where the scene sits on the only way out (full 4242: Mt. Moon after New Bark), a team the starter cannot beat is a softlock. | **Team by badges** (ADR 0008 amendment, .12): below the encounter's vanilla badges the rival fields the earlier team; at 0 badges, the counter-starter alone. |
| Rocket Base B1F exploding traps (coord, once each) | (a) A no-escape `BATTLETYPE_TRAP`. | Scaled; listed as forced. |
| Route 43 Gate Rocket toll (scene 0, branch by VAR_FACING) | (d) Facing down on the bottom warps, `PlayerStepsIn` walks the player off the 10x8 map to (4,8). Pressing up walks back in, so it is not a strand. | **Scene fix** (`catalog.sceneFixes`): that step is skipped on row 7. |
| Rivals out of order (Underground before Cherrygrove or Burned Tower) | (c) Only dialogue ("you beat me before"), the Underground rival arming Burned Tower's rival scene, and skipping the Eusine walk-on. Each battle picks its team from the starter flags, and no grant depends on the order. | None. |
| Route 29 tutorial, Cherrygrove rival, Cianwood Suicune, Rocket B2F/B3F bosses, Lance's room | Armed by the story step before them, not by the map. | None. |
| Push-back coord events (New Bark teacher, Route 32 cooltrainer, Rage Candy Bar merchant) | (d) They lock the player out of a passage. | Already catalog obstacles. |
| Elm's lab, Mr. Pokémon, Elite Four rooms, ports, Fast Ship, Ecruteak Gym | (d) Teleport or lock. | Already a vanilla start, key areas, script edges or forced edges (ADR 0005). |

- **How a guard works.** A guard ends its script before the first command
  (`script.command` returns `"end"`), so nothing in it runs. The scene stays
  armed and fires once the flag allows it.
- **Loops:** none. A scene script runs once per map load, and a coord event
  runs once per step onto its cell.

## Consequences

- `LOGIC_VERSION` is now `2026-11-29.5`. Dropping the Rainbow Wing grant
  changes which derived seed some inputs settle on (for example full seeds 4
  and 26, and johto 18 and 32). Seed 12345 keeps its layout in both scopes.
  Saved layouts are kept (ADR 0007).
- Pass rates over seeds 1–200 are unchanged:

  | Scope | Before | After |
  |---|---|---|
  | full | 57.0% | 56.7% |
  | johto | 38.5% | 38.6% |

  Vanilla still strands 0 in both scopes.
- **Seen in game** (johto 12345, checkpoint `j12345c-07`):
  - Going down the 2F stairs into Tin Tower 1F at 0 badges started nothing,
    and `EVENT_FOUGHT_SUICUNE` stayed false.
  - A Rocket Base B1F Koffing trap (vanilla Lv 21) came out at Lv 8. The fight
    was won, and its script set `EVENT_EXPLODING_TRAP_1`.
- **Not yet seen in game:**
  - a scaled Suicune: that needs the Clear Bell, so it is covered headless,
    where the real Vm and `World:startScriptedBattle` build a Lv 9 Suicune;
  - the Radio Tower guard.
