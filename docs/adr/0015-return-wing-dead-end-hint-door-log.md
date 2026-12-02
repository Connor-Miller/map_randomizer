# 0015 — RETURN WING, the dead-end hint, the door log and the cap where players look

Date: 2026-11-29 · Status: accepted

## Context

- **Dead ends are legal.** The anti-strand proof (ADR 0006) guarantees a way
  home from everywhere, but that way may be a whiteout. In play the player
  only finds out by walking around a pocket. The j4242 run met two: the
  Mahogany Gym after Pryce (the takeover seals it) and the Blackthorn pocket.
- **Leaving one costs a battle.** The only exit is to lose on purpose.
- **Shuffled doors are hard to remember.** Nothing in game says where a door
  went the last time.
- **The level cap is invisible.** With LEVEL CAP on (ADR 0012), a capped mon
  silently "gained 0 EXP. Points!", and no screen showed the cap.
- The user approved all four (2026-11-29).

## Decision

### RETURN WING

- **A key item.** `RETURN_WING` ("RETURN WING") is registered like the Super
  Candy: `KEY_ITEM` pocket, untossable, one per save, handed over on
  `save.created` and `save.loaded`, never a second copy. It is never used up.
  `exports.returnItem = "RETURN_WING"`, and `exports.returnItemState` is
  `"key item"` once registered.
- **What it does.** It is the engine's Teleport, landing where the next
  whiteout would.
  - The landing is the mod's whiteout landing (ADR 0009): the last safe
    Center entered (`lastCenter`, while it is in `exports.safeCenters`).
  - The mod puts that Center in `save.blackoutMap` and queues the engine's own
    Teleport (`world.queuedFieldMove = { action = "teleport" }`). That gives
    the cart's "Return to the last #MON CENTER." line, the warp sound and
    `MAPSETUP_TELEPORT`, then `World:warpToSpawn`.
  - A Center is not a spawn row, so `World:healPoint` lands on its first warp:
    inside, on the exit mat, exactly where a whiteout lands.
  - The engine's own `blackoutMap` is put back on the next `map.entered`.
  - It doesn't heal, and costs no money.
- **How it is used.**
  - From the PACK, `item.use` claims the item, and the PACK closes the way it
    does for an Escape Rope (`exitToField`).
  - The item effect record runs the same code for any other way in
    (`Game2:usePartyItem`, which the bridge's `use_item` calls).
- **Refusals** stay in the PACK's message box, two 18-character lines a page:

  | When | Text |
  |---|---|
  | in battle | "Now isn't the time to use that." |
  | a script, text box, choice, map load or warp is running | "You can't use it during a scene." |
  | no safe Center yet | "There's no safe CENTER to go to. / Heal at a #MON CENTER first." |
  | already in that Center | "You're already at that CENTER." |
  | the league's locked rooms, the Battle Tower's rooms, the Fast Ship | "You can't use it in the LEAGUE." (and so on) |
  | the Bug-Catching Contest is on | "Not during the Bug-Catching / Contest!" |
  | the mod has no layout | "It doesn't seem to work here." |

- **Unlike Teleport, it works indoors.** The cart's Teleport refuses unless
  the map is a town or a route. Dead ends are mostly indoors (gyms,
  basements), so that rule would refuse the item exactly where it is meant
  to help.
- **No safe Center means no return.** Before any safe Center, a whiteout goes
  home. The item refuses instead, as the brief asked ("no Center yet").
- **The proof doesn't count it.** Strand.lua is unchanged. The item is a
  convenience, like the Super Candy.

### The dead-end hint

- **Question.** Can the player, as they stand, get back to the start without
  a whiteout? It is strand.lua's notion, asked of the player's real state
  rather than of the names a proof may assume.
  - **Where they stand.** The player's own region or regions
    (`world.nodesAt` on their cell).
  - **What they hold** (`mod/ui/held.lua`). It is the bridge's strict
    `liveHas` (`tools/bridge/route.lua`) read back into catalog names:
    - items from the bag;
    - badges from `ENGINE_*BADGE`;
    - story flags;
    - `HM_USER_*` from moves a party mon knows;
    - derived names from the logic world, so `hm_free` (ADR 0014) is
      followed.
  - **The walk** (`mod/ui/deadend.lua`) is a forward sweep that collects the
    key areas it meets, as `canReach` does. `{ none = X }` gates are read
    live.
  - **Fly** counts as a way back when an outdoor region is reachable with
    FLY.
- **The hint.** When there is no way back, a box shows "NO WAY BACK FROM HERE
  ON FOOT." with "RETURN WING or lose a battle → <area of the next whiteout's
  Center>". It reads "lose a battle → HOME" before any safe Center, or
  without the wing.
  *Amended 2026-12-01: the box is no longer drawn (user decision; it read
  as "you are stuck" when walking on, or the RETURN WING, still worked).
  The check still runs and `exports.deadEnd` still carries it for the AI
  bridge (`get_state.dead_end`).*
- **The takeover warning.** In a map with a gym, before that leader is
  beaten, when that win would grant TAKEOVER (any 7 badges, Johto and
  Kanto, since ADR 0016; never once the takeover has started, read live), the hint checks the win the way the bridge does
  (`DeadEnd.afterWin`). If reach from here loses the way home, or more than
  half of what was reachable, it shows "WINNING HERE STARTS THE ROCKET /
  TAKEOVER: GOLDENROD CLOSES AND / THIS AREA IS CUT OFF."
  - In the cart that gym is Pryce's.
  - Here it is any gym whose badge would be the seventh. In vanilla none
    cuts the player off (tested). On johto 4242 Pryce's does.
- **Cost.** It is computed when the player enters a map or changes region,
  and redone after a flag, a load or an option change. Results are cached
  per region and held state. A sweep is a few milliseconds.
- **Drawing.**
  - In `render.hud`, the box sits along the bottom of the GB frame in
    half-size GB text, 40 columns.
  - That is where text boxes go. Every text box, menu, battle or script
    hides the hint, and so does the map-name sign.
  - At the top it covered markers and sprites at the edge.
- **Export.** `exports.deadEnd = { stuck, respawn, respawnLabel, reason,
  warning, map, blackout }`.
  - `respawn` is a Center id or `"home"`.
  - `reason` is `"no way back on foot"`, the takeover text, or nil.
  - `warning` is the gym key area id.

### The door log and the GOALS screen

- **Recording.** A `warp.destination` wrapper (`mod/ui/qol.lua`) records
  every shuffled door the player goes through.
  - A shuffled door is one in the save's layout. Fixed doors (stairs,
    Center 2F) are left out, since they hold nothing to remember.
- **Storage.** It is kept per save as `doorLog`: door ids
  (`"MAP#warpIndex"`, logic/doors.lua) in the order found.
  - There is one id per pair, the side taken first. Going back through the
    partner adds nothing, since doors pair two-way.
  - The pairing comes from the save's own layout, so the log is at most
    about 230 short strings.
- **Export.** `exports.doorLog = { found, total, doors = { { from, to,
  fromMap, toMap } } }`.
- **The GOALS screen.** The start menu's GOALS row now opens a screen
  (`mod/ui/goals.lua`, registered as `MapRandomizerGoals`). It is drawn in
  the GB frame with the engine's font and box tiles (`mod.ui.Font`).
  - **GOALS page:** the same text the message window showed (`progressText`,
    with the OLD LAYOUT warning when it applies). A message page's lines are
    stacked, with a blank row between pages.
  - **DOORS page:** "DOORS found/total", then the log grouped by area. The
    area is the map's landmark name, from the player's own data.
  - **DOORS entries:** each door is two lines, "FROM MAP" and "→TO MAP", in
    shortened names ("VIOLET CENTER", "RUINS ..."). Each pair is listed under
    both of its areas, so a door is found from either side.
  - **Controls:** ◀▶ switches pages. ▲▼ scrolls a line (hold to repeat). A
    goes down a page (back to the top at the end). B or START closes it.
  - If the screen can't be registered, GOALS falls back to the message window
    as before.

### The level cap where players look

- **Party screen.** With the cap on, the prompt box's free first row reads
  "LEVEL CAP nn", and each mon at or over the cap gets "CAP" left of its
  level.
  - The party panel has no draw hook (`pokemon.level_visible` is a yes/no
    question asked mid-draw), so this is a `render.hud` overlay in the GB
    frame while `Gen2PartyMenu` is on top.
  - It skips rows under the item-result box, statused or fainted mons, and
    the TM ABLE view.
- **The EXP line.** Wrapping `battle.exp_award`: with the cap on and a
  recipient at it, the mod pays each recipient the cart's way (participants,
  then EXP.SHARE holders) through the seam's `applyShare`.
  - A capped mon is paid silently (`exp.gain` gives it 0; stat EXP still
    counts) and the battle says "<MON> is at / the level cap (nn)" once.
  - With nobody capped, or the cap off, the vanilla award runs.

## Consequences

- **Verified headless:**
  - **`tests/qol_test.lua`:**
    - the held-state reader;
    - dead ends on the vanilla world: Cianwood without SURF or FLY is stuck,
      and is not with a vanilla player's names or with FLY;
    - the takeover cut-off on a toy world, and none in vanilla Mahogany Gym;
    - door-log dedupe and grouping;
    - scene markers (ADR 0013).
  - **`tests/engine_qol_test.lua`** (the engine's Loader):
    - the item: registration, delivery, the `item.use` claim, every refusal
      fitting the box, and the landing on the exit mat;
    - the door log on the real warp hook;
    - the EXP line;
    - `exports.deadEnd`;
    - the TILT mirror.
- **Seen in game** (johto 4242, `out/qol/`):
  - `j4242s-23`, Mahogany Gym before Pryce: the takeover warning
    (`01-mahogany-gym-entry.png`).
  - `j4242s-24`, after Pryce: "NO WAY BACK ... RETURN WING or lose a battle →
    INDIGO PLATEAU" (`02`). START → PACK → Key Items → RETURN WING → USE
    (`03`) gave "Return to the last #MON CENTER." (`05`), and the player
    landed on Indigo Plateau Center's exit mat, (5,13) (`06`). Used again
    there, it was refused (`13`).
  - The party at the cap of 40: LEVEL CAP 40 and three CAP marks (`07`). A
    wild win printed "FERALIGATR is at the level cap (40)" (`08`).
  - GOALS (`09`), and DOORS after five doors (`10`, `10b` scrolled).
- **Coupling.** These reads are guarded; an engine change costs the feature,
  not the game:
  - `world.queuedFieldMove` and `save.blackoutMap`;
  - the PACK's `showMessage` and `exitToField`;
  - `world.mapSign`, `world.mapScenes`, `world:engineFlagId` and
    `world:engineFlag`;
  - the party menu's `party`, `itemResult`, `submenu` and `tmhm`;
  - the battle's `party`, `emit` and `monName`.
- **Limits:**
  - **The summary screen has no CAP.** Its level is a computed placement,
    not drawn where a hook could draw beside it.
  - **Other mods' `battle.exp_award` wrappers.** While someone is capped, the
    mod's award replaces any inner `battle.exp_award` wrapper's.
  - **Hint false alarms.** The hint is as good as the catalog: a debug
    teleport into a region the player never walked to can read as a dead end.
    The bridge's planner agreed in the one case seen (Burned Tower 1F from
    `j4242s-14`).
  - **The held state comes from the bridge.** `ui/held.lua` copies the
    bridge's flag table. The bridge could load it instead of keeping its own
    `STORY` copy.
