# 0013 — NPC markers: who on this map still has something for you

Date: 2026-11-29 · Status: accepted

## Context

- Shuffled doors drop the player into towns and houses out of story order, and
  nothing shows which of the people there still matter: an unbeaten trainer,
  a gift not yet given, a trade not yet made, a story beat still to play.
- The mod ships no ROM-derived data (ADR 0004), so the answer has to come from
  the player's own imported data at runtime: the map objects and the decoded
  script rows (`data.gen2Scripts`).
- The AI bridge wants the same answer as data.

## Decision

- **A marker** is a small bubble drawn over an object's head. Its kind:

  | Kind | Glyph | Source |
  |---|---|---|
  | `trainer` | red `!` | a trainer object (type 2) whose beaten flag is clear, or a script that runs `loadtrainer` … `startbattle` (gym leaders, rivals) |
  | `battle` | red `!` | a script that runs `loadwildmon` … `startbattle` (Sudowoodo, the Electrodes, Lapras) |
  | `story` | amber `!` | the scripted object nearest a catalog key area (within 2 cells, one per key area) with anything pending, including a `setevent` of a flag that is still clear (Kurt, Jasmine at the lighthouse, Elm) |
  | `trade` | blue `≡` | `trade N` while the save's trade bit N is clear |
  | `gift` | green `+` | `giveitem`, `verbosegiveitem`, `verbosegiveitemvar`, `givepoke`, `giveegg`, `givepokemail` |
  | `item` | small yellow diamond | an item ball (type 1) still on the map |

  When an object has several, the first in that order wins.
- **Classification** (`mod/logic/interest.lua`, pure Lua). Each object's
  script is walked once, following every branch (`iftrue`, `iffalse`,
  `if*`, `sjump`, `scall`, `farscall`; `end` returns from a call).
  - The walk tracks the tests on each path: `checkevent` (event flags),
    `checkflag` (engine flags) and `checkitem` (the bag).
  - Each grant it reaches is recorded as a **site**, with those tests.
  - A site is **live** when every test on its path holds now. A test the walk
    cannot read (`yesorno`, `checkpoke`, `readvar`/weekday, `random`,
    `checkcode`) holds both ways.
  - Paths through `checkmoney`, `checkcoins`, `takemoney`, `takecoins` or
    `pokemart` are purchases, so they are not gifts.
  - Objects hidden by their event flag are never marked.
- **When it runs** (`mod/markers.lua`):
  - **Classify** on `map.entered`. The walk is memoised by script key for the
    session, and per map by object count.
  - **Re-evaluate** (a few flag reads per entry) on `flag.changed`,
    `save.loaded`/`created`, `world.object_toggled`, `map.reloaded`,
    `world.tod_changed`, `mod.options_changed`, and once each time the world
    comes back from a text box, menu, battle or warp. That catches trades,
    engine flags and the bag, which raise no `flag.changed`.
  - The whole cart (388 maps) classifies in about 0.02 s in LuaJIT.
- **Drawing:**
  - In `render.hud`, in window space. `mod.world:overworld()` is the live gen2
    World. Each NPC goes at `((px + 8 − camera.x) · zoomScale, (py − 4 − camera.y) · zoomScale)`,
    the way `World:drawPeople` places it, with the 4 px sprite lift.
  - One GB pixel is one `zoomScale` unit, so the bubble stays on the game's
    pixel grid at every zoom. It bobs by one pixel every half second.
  - Nothing is drawn:
    - while `World:busy()` (a script, text box or choice box);
    - while a battle or any state is on the stack (menus);
    - during a fade or a pending warp;
    - for NPCs off screen.
- **Not the engine's emote art.** `World.emoteImages` is reachable through
  the native World, but the shock bubble is 16×16. It means "a trainer
  spotted you", and it needs the palette shader path to look right. A
  standing copy over every trainer would read as being spotted. The mod draws
  its own 7×8 glyphs instead.
- **Option `npc_markers`:** `on` (default) or `off`. It is read live.
- **Export:** `exports.markers` is a plain list
  `{ { x, y, kind, label, object } }` for the current map. `x, y` is the
  object's cell when it was last evaluated. `exports.markersMap` is the
  current map's id. `label` is a trainer's class and name, the item, the
  Pokémon, `TRADE <give> FOR <get>`, or the key area id.

## Consequences

- **Verified** on johto seed 12345:
  - Route 32 at 0 badges showed the 8 trainers the bridge lists. Bird Keeper
    Peter's `!` was gone after the win. The Roar guy's `+` was gone after
    TM05.
  - Markers hid under a text box.
  - Ecruteak Gym after Morty showed none. Goldenrod Dept Store 5F showed a
    trade and a gift.
  - Jasmine at the lighthouse showed `story`, and it cleared after her
    request.
  - Blackthorn Gym 1F listed Clair and three Cooltrainers.
- **Tested** (`tests/markers_test.lua`): the number of trainer objects and
  item balls matches pret (333 and 178). Spot checks cover trainers, gifts,
  trades, story and items, set by hand to before and after.
- **False hits:**
  - **Gifts gated by a test the walk cannot read:**
    - weekday gifts (the TM27/TM21 receptionist, the weekday siblings);
    - "is your Pokémon happy" (`readvar`);
    - Odd Egg style `random`;
    - repeatable gifts with no flag (the Battle Tower prize, the Lucky
      Number Show when its engine flag reads clear).
  - **Story NPCs** whose path sets a flag that a later script clears again.
  - **Pending one-shot scenes** that only change text.
- **Misses:**
  - Grants from scene scripts and coord events: Mr. Pokémon's Mystery Egg,
    the Route 32 "Wait up!" Miracle Seed, Lance's HM06. These have no object
    to mark.
  - Grants inside a `special`, a `callasm` or a std script (`callstd`,
    `jumpstd`).
  - bg events (hidden items, signs).
  - Fruit trees.
  - The Burned Tower rival: a type-2 object with no trainer record, whose
    battle is a coord-event scene.
- **Display limits:**
  - A bubble whose NPC stands at the top screen edge can fall off screen.
  - Under TILT or a mod world pipeline the bubble is placed flat, so it is
    off the tilted sprite.
  - A faithful-box layout shifts the playfield, and the bubble ignores that
    shift.
- **Coupling:** the drawing reads `World` fields (`npcs`, `camera`,
  `zoomScale`, `busy`, `engineFlag`, `hasItem`, `fade`, `pendingWarp`). The
  portable API has no camera or NPC-position query. Each read is guarded, so
  an engine change costs the markers, never the game.

## Amendment (2026-11-29): gym leaders stay marked until their TM

A gym leader's badge or TM can come after the battle. Whitney cries first,
and Clair sends you to the Dragon's Den. While that is pending, the gift
sites' conditions are false and no marker showed. A leader entry (a gym key
area's NPC) now keeps a story marker until the leader's TM event is set
(`Interest.LEADER_TM`: EVENT_GOT_TM31/49/45/30/01/23/16/24). The checker's
`event` takes a flag name as well as a number (mod.world:getFlag already
does).

## Amendment (2026-11-29): story NPCs by home cell; unreachable items

- **The bug.** In Elm's lab the Cyndaquil ball showed `story ELM_EGG` in a fresh game, reproduced through the bridge. Elm's intro runs `moveobject ELMSLAB_ELM, 3, 4`, and the engine writes that into the map's own object rows. The lab was classified with Elm away from (5,2). The nearest object to the ELM_EGG key area was then the ball at (6,3), so the ball inherited Elm's key area.
- **The fix.** `markers.lua` records every object's cell at mods.loaded. `Interest.classifyMap(..., { home = ... })` matches story NPCs by those home cells. In game, the three balls now read `gift` before a starter is taken. A test moves Elm and checks both the fix and the old behaviour.
- **Unreachable items stay marked.** An item ball the player can't reach yet (Burned Tower B1F's TM Endure sits behind a Strength boulder) is still marked. Hiding it soundly needs the logic world and the player's held names per map. Markers say what an object still has; whether it can be reached is the planner's question (`route_to`, `walk_to`). Not changed.

## Amendment (2026-11-29): scene gifts and battles; placement

- **Scene markers** (`mod/ui/scenes.lua`). A map's coord events and scene
  scripts are walked like an object's script. `Interest.analyze` is the
  walker, and `Interest.siteLabel` is now exported read-only for this.
  - **What counts.** A gift, trainer battle, wild battle or trade they start
    is pending while the map's scene (`world.mapScenes`) is the event's scene
    and its tests hold (Interest's rules).
  - **Deferred scenes.** `sdefer` is not a branch to the walker, so a scene's
    deferred body is walked too (Mr. Pokémon's).
  - **Where it is drawn.** Over the first map object the script turns, moves
    or emotes over (script object n is map object n − 1). With no such
    object, it goes on a coord event's own cell (`exports.markers` entries
    carry `scene = true`, and `cell = true` for a cell). A scene held by a
    scene guard (ADR 0010) is not marked.
  - **In game.** The Burned Tower rival is a coord event in scene 1. Eusine's
    deferred intro sets scene 1, and then the rival shows a red `!` (`RIVAL ?`,
    the player-named rival's trainer name).
  - **Headless.** Mr. Pokémon's MYSTERY EGG marks Mr. Pokémon in scene 0. The
    Route 32 "Wait up!" Cooltrainer marks MIRACLE SEED once Elm's aide has
    given the egg, and the marker goes once the seed is taken.
  - **Still missed.** A scene script that runs on entry (Mr. Pokémon's) shows
    its marker for no visible frame, since the scene starts at once. Lance's
    HM06 and grants inside specials or std scripts are still missed.
- **The top edge.** A bubble that would go above the window is drawn beside
  its NPC's head, to the right, or to the left at the right edge. An NPC
  wholly above the window gets none: an early version pinned those bubbles to
  the edge.
- **TILT.** The bubble rides with its sprite onto the foot's projection, as
  World:drawTilted's billboard moves it.
  - `mod/ui/tilt.lua` mirrors the engine's `Tilt.viewGrowth` and
    `Tilt.groundPoint`, since a mod may not require it, at the live level
    (`game.options.tilt`).
  - `tests/engine_qol_test.lua` checks the mirror against the engine's own
    `src/render/Tilt.lua` at all three levels and two window sizes: 0 px
    apart.
  - It wasn't checked live: turning TILT on in game writes the identity's
    `options.lua`.
  - The 0.25 s ease between levels is not followed.
