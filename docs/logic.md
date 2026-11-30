# Seed logic

How `mod/logic/` turns the player's Crystal data into a beatable, two-way door
layout, what it models, and what it does not. ADR 0002 is the goal, ADR 0005
the first build's decisions, ADR 0006 the HM-user rule, the anti-strand
check and completion, and ADR 0007 the `johto` scope.

## Pipeline

```
maps + tilesets + pokemon + encounters
                ──► regions.lua (per-map regions and intra-map edges)
                ──► doors.lua   (doors, pairable or fixed, with the reason)
                ──► world.lua   (one graph: regions as nodes, fixed edges, door slots,
                                 catalog obstacles/patches/key areas/script edges)
                ──► catch.lua   (encounter sources, HM_USER rules)
seed ──► shuffle.lua (pairs every pairable door) ──► logic.lua (sphere sweep)
     ──► strand.lua  (anti-strand check) ──► seed.lua beatable(world, seed) → derivedSeed, layout, proof
completion.lua: the 22 goals of a complete run (separate from the gates)
```

Everything is pure Lua 5.1 / LuaJIT, deterministic (sorted iteration, own PRNG in
`prng.lua`), with no `io`, `os` or `math.random`. The same files run offline
(`tools/`, `tests/`) and inside the mod. The mod loads them through
`mod:read` + `load` because the sandbox's `require` only resolves engine modules.

## Regions (`regions.lua`)

Cells come from the map's blocks and the tileset's collision quads, read with
the cart's rules (copied from gen1recomp `Permissions.lua`, Crystal's
side-wall fix on):

| Cell | Class | Notes |
|---|---|---|
| `LAND` permission | land | ledges hop two cells in their direction; ice slides until non-ice floor, a refused step, or a warp tile (which fires) |
| warp collision with a `warp_event` (door, stairs, cave, ladder, pit, panel) | hole | stepping on it leaves the map |
| carpet with a `warp_event` | land | warps on a press, so it belongs to its region |
| `warp_event` on plain floor | land | arrival-only: `CheckWarpTile` never fires there |
| `WATER` permission | water | whirlpool, waterfall and current tiles are their own classes |
| cut tree | cut | |
| catalog obstacle / rock / boulder object | obstacle | each cell is its own region |
| anything else | wall | |

A **region** is a strongly connected set of cells under free moves. Edges
between regions carry a tag: `SURF` (land to water), `WHIRLPOOL` (onto a
whirlpool), `WATERFALL` (climbing a waterfall tile; going down is free), `CUT`,
or an obstacle id. Ledge drops and currents are free one-way edges. Entering
*and* leaving an obstacle cell need its requirement, so a player who arrives
behind a guard (a staircase whose forced step lands on him) cannot walk past.
An obstacle with a `pass` direction is free in that direction only: Route 32's
Cooltrainer scene pushes you up toward Violet, so `pass = "up"` lets the
player head north without the egg and still stops them going south.
`pass = "out"` gates only the walk onto the cell. Leaving it in any direction,
and taking a warp on it, are free. This is for a door tile with a coord event
that pushes you off: Wise Trio's room (7,4) walks you two steps back west on
any step onto it until Koji, and Koji needs the Clear Bell. A player who
arrives on (7,4) through the door has not stepped onto it, so they can leave
again at once. `luajit tools/audit.lua --door-coords` lists every coord event
on or beside a warp tile that moves the player. Besides Wise Trio's, the cart
has only story walks there: the Magnet Train arrival, the Burned Tower rival,
and the GS Ball / Celebi scenes, which are never armed in play.

A person who never moves away is a wall on every map: a standing movement
(`catalog.standingMovements`: STILL, STANDING_*, SPINRANDOM_*, POKEMON,
BIGDOLL...), no event flag (always shown), and not an item ball. Exceptions
are a catalog obstacle on the cell, or `catalog.npcLeaves`. People with a flag
come and go with the story and stay passable. The Route 32 Cooltrainer at
(19,8) is one such wall, so going south past him is the coord event at (18,8),
which waits for the Togepi egg. The single-NPC chokepoints this closes are
real: Battle Tower and link-room receptionists, Ecruteak Gym's sage and granny in front of
its pits, Lavender Radio Tower and Silph Co. guards on their stairs, and the
Fast Ship's sailor.

A **big object** (`catalog.bigMovements`: BIGDOLLSYM, BIGDOLLASYM, BIGDOLL)
covers 2x2 cells from its own cell, the top left: IsNPCAtCoord hands the
coordinate to WillObjectIntersectBigObject, and the engine's `NPC:covers`
does the same. Walls, ice solids and a catalog obstacle on the top-left cell
cover the whole footprint. In Crystal that is Vermilion's Snorlax (34,8)-(35,9)
and the bedroom's big doll. Until .12 only (34,8) was gated, so Route 11's
edge at (39,8) "walked" to the rest of Vermilion; full 4242 shipped a one-way
pocket (Lavender, Routes 11-15, Violet Gym, the Route 32 Center) entered from
the Wise Trio room, with "0 strandings".

On maps with ice, every object is a wall: trainers and Pryce stop a slide.
`catalog.iceStoppers` are the exception (Ice Path B2F's boulders, there only
once pushed down from B1F). A slide that meets one branches into "stops in
front" (needs the boulder) and "slides through" (`{ none = ... }`) (ADR 0011).
`logic/ice.lua` (`Ice.moves`, `Ice.route`) gives drivers the same moves press
by press.

**Flash is ignored**: dark caves are treated as walkable. On the cart Flash
only widens the view in a dark cave; it never gates a step.

Warp exits: the regions next to a hole that can step onto it (or holding a
carpet). Arrivals: the cell below a door, stair or cave (`DOOR_FORCED` makes the
player step down), else the neighbours of a ladder, pit or panel, else the cell
itself.

## Doors (`doors.lua`)

A door is the run of touching warp tiles on one map with one destination map.
A door is **pairable** when its vanilla partner points back at it, both fire, and
neither is fixed for a reason below. Otherwise it is **fixed** and keeps its
vanilla target as a fixed edge. Crystal 1.1: 962 doors, **758 pairable (379
pairs)**, 204 fixed:

| Reason | Count | What |
|---|---|---|
| `return_map` | 69 | on or into a map that uses the 0xff return warp: every Pokémon Center's 2F stairs, `POKECENTER_2F` and the link rooms, both dept. store elevators and their floor doors, the Fast Ship and the two ports' ship doors |
| `one_way` | 72 | pits and holes and their landing tiles: Burned Tower, Ecruteak Gym, Olivine Lighthouse, Ice Path B1F, Blackthorn Gym, Victory Road, Ruins of Alph chambers, Rocket Base B1F trap; plus unused beta maps whose doors never fire |
| `excluded` | 33 | catalog `excludedMaps`: the Elite Four chain (Will's room to the Hall of Fame and the Indigo Plateau door into it), the Battle Tower rooms, and the vanilla start (the player's house, Elm's lab and house, the neighbour's house, ADR 0005) |
| `scripted` | 14 | a tile inside a block a map script changes (Mahogany Mart's hidden stairs, the Goldenrod basement door, Burned Tower hole and ladders, Tin Tower stairs), or named in `fixedDoors` (the Magnet Train car doors) |
| `asymmetric` | 12 | the vanilla partner points elsewhere (unused `*_POKECENTER_2F_BETA` maps, the Bug Contest park) |
| `return` | 4 | the 0xff doors themselves |
| `group` | | catalog `fixedGroups`: a door between two maps of one group (Olivine Lighthouse, Team Rocket Base, Tin Tower) keeps its vanilla stairs; the group's entrances are still shuffled (ADR 0006, .11) |

The counts above are from before the trap doors of .11 (`fixedDoors`: Route
27's Tohjo Falls door, five Goldenrod takeover pockets, the Underground's
locked door, two Ruins ledge pockets; plus the groups). `tools/seed.lua`
prints today's counts.

Elevators keep working in the logic: the car's 0xff door reaches every floor
that has a door into it.

The hook routes door A to its partner B's **arrival tile**: the warp that B's own
vanilla partner targets. That is the tile vanilla already lands players on, so it
is always a valid standing spot.

## Requirements catalog (`catalog.lua`)

Hand-written names, flags and coordinates from pret/pokecrystal `maps/*.asm`.
Each entry names the script it models.

- **field moves** (`fieldMoves`): `CUT` = HM01 + Hive + `HM_USER_CUT`, `SURF` = HM03 +
  Fog + user, `STRENGTH` = HM04 + Plain + user, `WHIRLPOOL` = HM06 + Glacier + user,
  `WATERFALL` = HM07 + Rising + user, `FLY` = HM02 + Storm + user, `ROCK_SMASH` =
  TM08 + user (no badge). See "Catching and HM users".
- **derived capabilities**: `CAN_CATCH` = `BALLS` + `STARTER`; `TAKEOVER` = any 7 badges, Johto
  and Kanto (the cart runs `RadioTowerRocketsScript` when a takeover gym's
  win makes VAR_BADGES exactly 7; the mod's guard runs it for any 7th,
  ADR 0016), `EIGHT_BADGES` (Victory Road
  Gate), `ALL_BADGES` (Oak opens Mt. Silver), `POKE_FLUTE` = Pokégear + Radio
  Card + EXPN Card.
- **obstacles**: cells blocked until a requirement holds. Examples: New Bark's teacher
  (starter), Route 32's cooltrainer (Togepi egg after Zephyr), the Azalea well
  Rocket (Kurt), Sudowoodo (Squirtbottle), the Ecruteak Gym gramps (beasts
  released), Tin Tower and Wise Trio sages (Clear Bell), the Rage Candy Bar
  merchant on Route 44 and the Radio Tower 2F black belt (takeover), the
  Victory Road Gate badge check and black belts (Mt. Silver opened, Snorlax
  woken), Snorlax (Poké Flute), the Magnet Train officers (Pass + power), the
  bicycle checks, the Olivine and Vermilion gangways. Rocks need Rock Smash and
  boulders need Strength, read off the map's own objects.
- **patches**: a map script's `changeblock`. `open` patches unlock a block when
  something happens (Mahogany Mart stairs, Rocket Base doors, Radio Tower 3F
  shutter, Blackthorn Gym boulder bridges, the Goldenrod underground shutters).
  `close` patches lock a block until something happens (the basement door, the
  Burned Tower hole, the Tin Tower stairs, the Route 19 rocks), or lock it for
  good (Celadon's roof stairs).
- **key areas** (70): every gym leader, HM and key-item giver, and story event
  on the way to Red, Johto and Kanto. Tin Tower's Suicune is not one: the
  Rainbow Wing needs the Elite Four and all three beasts owned, so the logic
  never grants it and the 1F stairs stay closed (ADR 0010). Each names its map and NPC cell and what
  it grants. `tools/seed.lua` lists them.
- **script edges** (the sweep may travel them): the S.S. Aqua (Olivine 7,15 →
  Vermilion 7,17 and Vermilion 7,11 → Olivine 7,23, S.S. Ticket), the Magnet Train
  (Goldenrod ↔ Saffron, Pass + power), the Indigo Plateau teleporter to New Bark
  (until the Hall of Fame).
- **forced edges** (one-time script warps the player does not choose; only the
  anti-strand check uses them): the Slowpoke Well ride to Kurt's house, the
  closed Ecruteak Gym's warp to the city, the Hall of Fame trip home.
- **pocket maps**: Pokémon Center 2F and the link rooms, the Battle Tower rooms,
  the Fast Ship. Entered and left the same way, no key area inside, so the logic
  does not enter them (and the shared 2F can never join two Centers).
- **optional key areas**: ball marts (`BALLS`), the three rods, and the encounter
  sources. Collected when reached, never required.
- **excluded maps / fixed doors**: see Doors.

The one non-monotone gate: four Goldenrod Rockets stand in front of doors only
while the Rockets hold the Radio Tower. `{ none = "TAKEOVER" }` expresses
"before the takeover". The sweep recomputes reach every sphere, so a
temporarily closed cell is handled.

## Scope

`World.build(..., scope)` / `Seed.world(maps, tilesets, { scope = ... })`.
`full` is the whole game (goal Red). `johto` ends at the league (goal Champion
Lance, the `ELITE_FOUR` key area). Kanto and the post-league maps are taken out
by the cart's own map `landmark` (`catalog.scopes`; ADR 0007 has the ranges and the
league-path exceptions). Out of scope means:

- no key area or optional source there;
- every door on or into them is fixed (`out_of_scope`);
- every fixed edge into them needs `OUT_OF_SCOPE`, which is never granted.

The Johto pool is 468 doors (234 pairs). The Johto vanilla run reaches Lance in
sphere 14 with 0 strandings.

## Levels

The level cap (`Scaling.levelCap`, ADR 0012) is the scaled ace of the next
required opponent. It is in-game only and never touches the logic.

The logic is access-only: it never asks whether a battle is winnable. Level
scaling (`scaling.lua`, ADR 0008) makes any order the doors allow playable by
fitting wild and trainer levels to the badges held at battle time.

Static battles (a script's `loadwildmon`) scale too, through the
`script.command` hook (ADR 0010). They keep the species. A legendary gets
the next gym's ace, and anything else gets the curve + 4.
`catalog.staticBattles` lists them all; `logic/forced.lua` `forMap(world,
map)` returns the ones that start on their own (Tin Tower's Suicune, the
Rocket Base traps), with their region, for a driver to warn about.

**Scene guards** (`catalog.sceneGuards`, ADR 0010) are scenes that do harm
when a door brings the player there early. The mod ends their script before
it starts until a flag allows it:

- Tin Tower 1F's Suicune waits for the Clear Bell.
- Radio Tower 5F's fake director waits for the takeover.

The logic needs nothing for them: the guard keeps the game in the order the
catalog already assumes.

## Changeblock audit and manual steps

Every `changeblock` in pret's map scripts was diffed against `catalog.patches`,
by block and by the callback it sits in.

- **Modelled:** the Ruins of Alph chambers (Kabuto, Omanyte, Aerodactyl, Ho-Oh).
  Their floor opens into the Inner Chamber only after the Unown puzzle, and their
  wall stays shut, since it leads only to the optional item rooms.
- **Covered by design:**
  - the Elite Four doors: a fixed chain and one key area;
  - the Goldenrod switch shutters (`changeugdoor`): `ug_shutter_*`;
  - Dept. Store B1F's weekday box layouts, kept closed (conservative).
- **Irrelevant:** the Dept. Store Roof's sale boxes (one warp).
- **`MAPCALLBACK_CMDQUEUE` stone tables:** a boulder pushed down a hole is a
  key area at the boulder (Strength) that grants the floor below. Blackthorn
  Gym 2F's three become `BLACKTHORN_BOULDER_<n>` (the 1F bridges' patches),
  and Ice Path B1F's four become `ICE_PATH_BOULDER_<n>` (B2F's ice stoppers;
  ADR 0011).

`logic/manual.lua` names the steps the logic treats as free but a driver cannot
walk: key areas with `manual = true`.

- The Goldenrod switch room has a second way in. The EMERGENCY switch at
  (20,11) sits on the warehouse side, and one flip opens shutters 3, 5, 6,
  8, 9 and 11, the same set as switches 3, 2, 1. It is the manual key area
  `UG_EMERGENCY_SWITCH` and also grants `UG_SWITCHES`. Seen in game on johto
  4242: from (20,12), after one flip, `walk_to(10,2)` reached the switches.
- `Manual.solved(world, id, getFlag)` reads a step's `solved` flags:
  - the Unown puzzles use `EVENT_SOLVED_<X>_PUZZLE`;
  - the switch puzzle is solved when one of the shutter sets on the path from
    the switches to the warehouse door is open (`EVENT_DOOR_<n>_OPEN`; the ten
    minimal sets come from the region graph with one name per shutter).
- The switch step also carries `sequence`. From all off it is Switch 3, then
  2, then 1, which opens 3, 5, 6, 8, 9 and 11. Turning every switch off first
  resets the room. The order matters because each switch position opens some
  shutters and closes others, leaving the rest as they were.
- `Manual.talkBlockers(world, map)` lists people who stand in a one-cell
  passage until talked to. The logic counts the cell as open. Eusine in Burned
  Tower B1F (10,12) is one: he appears when the beasts are released, and
  talking makes him leave for good (`EVENT_EUSINE_IN_BURNED_TOWER`).
- `Manual.boulders(world, map?)` lists the Strength boulder puzzles, one
  entry per map and kind:
  - `hole` puzzles (Ice Path B1F, Blackthorn Gym 2F): each boulder's start
    cell, its hole, the flag set once it has fallen, and what it grants;
  - `path` puzzles (Cianwood Gym, Union Cave B1F, Mt. Mortar and others):
    boulder cells the logic crosses with Strength. They have no done flag,
    because they reset when the map reloads.
  - Both carry `catalog.boulderNotes` (push order and the like).
- `catalog.sceneFixes` skips one command of a scene that misbehaves when a
  shuffled door brings the player in from the other side. Route 43 Gate's
  toll steps the player down when they face down, which from the bottom warps
  would leave the map.

- `Manual.forCell(world, map, x, y)` and `Manual.forRoute(world, cells)` say which steps a route crosses.
- `Manual.steps(world)` lists them with their panels.

## Catching and HM users (`catch.lua`)

With `hm_free` on (the default, ADR 0014) the seven HM field moves need only
the HM and the badge: `<NAME>` drops `HM_USER_<MOVE>`, which is still derived
for drivers. ROCK_SMASH, a TM, keeps its learner. The rest of this section is
the learner rule used with the option off.

`HM_USER_<MOVE>` holds when every starter's family learns the move (the
player may pick any starter; families follow level, stat and happiness
evolutions). With that rule, CUT, ROCK_SMASH and STRENGTH qualify. It also
holds with `CAN_CATCH` plus a reachable encounter of a species whose family
learns the move. Encounter sources are built from the player's
`encounters` and `pokemon` tables:

- **grass**: land regions with an encounter tile. In CAVE/DUNGEON maps that is every
  land region (`CanEncounterWildMon` skips the grass check there).
- **water**: the map's water regions.
- **fish**: water regions and the shore beside them, one source per rod.

Time of day is ignored. Gift Pokémon and trades are not used. `BALLS` come
from Elm's aide after the egg, or from any ball mart (money assumed).

`Catch.learnerSources(world, move, result?)` answers "where do I catch a
Waterfall user". It lists every encounter table the logic counts whose
species family learns the move, as `{ species, map, method, source, sphere }`
sorted by sphere, and says whether every starter learns it. On johto 4242,
Poliwhirl surfing on Route 30 is there.

Blackouts: `world.wildNodes` is the set of regions where the logic counts a
whiteout as possible (grass, cave floor and surfing). A driver that wants
"where can I black out from here" walks to the nearest of them under what
the player holds.

## Shuffle (`shuffle.lua`)

Islands are what is connected without any pairable door, ignoring
requirements. The layout grows
from the start's island. Each step takes an open door the player can actually
use under the state collected so far, and pairs it with a door of an unplaced
island. While the usable open doors are `Shuffle.LOW` (3) or fewer, the next
island is one that keeps the frontier open under the state so far: arriving
through the drawn door, a walk inside it (requirements as they stand) reaches
another of its doors usable now, or failing that a key area that grants
something new. Only if none does, an island whose free edges continue to
another door; then any. When every island is placed, the leftover doors pair
at random. Every pairable door is paired exactly once and every island is
connected to the start.

Without the lookahead, two in three failed attempts had run out of usable
doors with islands left (every open door behind an item in an unplaced
island). Pass rates on seeds 1–200, sweep plus the full strand proof (.11,
hm_free on): johto 39.5% at 39 ms an attempt, full 52.5% at 81 ms;
`beatable` needs 2–3 attempts, 0.15 s (johto) and 0.23 s (full) after the
world is built (ADR 0006 amendment).

## Sweep (`logic.lua`)

Sphere 0 is what is reachable from the start with nothing. Each sphere collects
every reachable key area whose requirement holds, adds its grants and the
derived capabilities, and sweeps again. It stops when a sphere collects
nothing. **Beatable** = every key area collected and the goal (`RED`, Red in
Silver Cave Room 3 after the Elite Four) among them. Requiring every key area
means a beatable seed also needs all 16 badges and Oak, even when doors bypass
the vanilla Mt. Silver gate.

`beatable(world, seed)` tries `derive(seed, 0)`, `derive(seed, 1)`, … up to 2000 and
returns the first that passes the sweep **and** the anti-strand check. Attempt 0 is the seed itself, so a derived seed
reproduces itself.

## Stranding (`strand.lua`)

The sweep is monotone: once reached, a region stays reachable. `strand.lua`
proves that for each layout, and `beatable()` rejects the layout if the proof fails.

- **necessary(n)**: the names x without which region n is unreachable (the
  collection fixpoint with x never granted, `none` gates open). Any player at n
  holds them.
- **safe**: the start; then every region that gets back to the start under its
  necessary names; then, to a fixpoint, every region that reaches a safe
  region, or whose every used incoming edge a→n leads back to a or to a safe
  region under necessary(a) ∪ necessary(n) ∪ the edge's definite names.
  Getting back may also mean blacking out (wild battles here and a party) or Fly
  (outdoors with FLY).
- **Two kinds of safe.** A region is *absolutely* safe when it walks, flies
  or blacks out home, or reaches another absolutely safe region. It is safe
  *relative to its entry* when the per-edge rule proves it: every edge into
  it leads back to its source.
  - Only absolutely safe regions are targets for other regions, whether by
    walking or as the per-edge rule's fallback.
  - A region proven by the per-edge rule only promises a way back to
    whoever came in, so using it as a target is circular. Johto 4242 shows
    how: Blackthorn Gym 2F's hole drops into a 1F pocket whose only door is
    the Dance Theater. The theater "walks back" into the pocket, and the
    pocket "reaches" the theater. With no wild cells and no Fly, that was a
    softlock.
  - Blackthorn Gym's 1F↔2F stairs stay vanilla (`catalog.fixedDoors`). Each
    2F hole drops into a 1F pocket closed by the boulder bridges, and the
    stairs are that pocket's way back up.
- **forced moves** are checked from their landing under the source's names.
- **Strandings** are the reached regions that are not safe. A beatable seed has 0.

Blacking out counts as a way back only because the mod makes a whiteout land
inside the last **safe** Pokémon Center entered, or at home (ADR 0009). The
engine alone would land on a spawn row, or on a route's first warp, that the
player may never have visited.

- The check runs in two phases. Phase 1 uses walking and Fly only, without the
  per-edge rule.
- A Center whose landing node phase 1 proves is a safe respawn (the result's
  `safeCenters`, `exports.safeCenters`). The mod remembers only those.
- Phase 2 then adds blackouts and the per-edge rule. A Center that is safe only
  by blacking out is not a respawn: that would be circular, as johto 12345
  showed.

Soundness and limits are in ADR 0006. The proof lists every one-way edge in use
(all covered by the region check), the forced moves and any failure.

## Completion (`completion.lua`)

A complete run beats the 16 gym leaders, the Elite Four, Champion Lance and
Red, in any order (`full`), or the 8 Johto leaders, the Elite Four and Lance
(`johto`, 13). Pass the scope: `Completion.list(scope)`,
`evaluate(getFlag, scope)`, `flags(scope)`, `spheres(result, scope)`. Each
defaults to `full`. The logic never gates the league or Red on badges. Each item
names the pret flag its winning script sets. Red's is `EVENT_RED_IN_MT_SILVER`
after `EVENT_BEAT_ELITE_FOUR`, because there is no `EVENT_BEAT_RED`.
`evaluate(getFlag)` counts them. The spoiler and proof show the first sphere
each is possible. In game, the start menu's GOALS row shows the counts.

Completion is **sticky**: "beaten" means beaten at least once.

- Entering Indigo Plateau's Pokémon Center 1F (every entry, a whiteout
  landing there included) clears `EVENT_BEAT_ELITE_4_*` and
  `EVENT_BEAT_CHAMPION_LANCE` for the rematch. `EVENT_BEAT_ELITE_FOUR` and
  the leaders' flags are never cleared.
- On every `flag.changed` that sets a flag, the mod adds whatever holds now
  to a per-save record, `completed` (`Completion.record`).
- `exports.completed` lists the ids, and the GOALS row counts them.
- `evaluate(getFlag, scope, stored)` ORs the record with the live flags.
  Leave `stored` off for the old behaviour.

## Assumptions and simplifications

1. **Monotone reach, proven per seed** (see Stranding). Escape Rope, Dig and
   Teleport are not counted as ways back.
2. **No battle strength.** The logic does not model levels, trainers or wild
   battles (level scaling handles that in game, ADR 0008). It only requires the
   starter for battles. The start stays vanilla
   so the starter comes first.
3. **HM users** are modelled (catch.lua). Levelling a starter to evolve it is
   assumed, and so is teaching the HM.
4. **Puzzles assumed solvable once inside.** These are reduced to "reach it and
   have the HM": a boulder pushed down a hole (the key area at the boulder
   needs Strength), other boulder pushes (a boulder cell needs Strength), the Goldenrod
   underground switch puzzle (reaching the switches opens every shutter), the
   Rocket Base electrodes, the Ilex Farfetch'd herding, the Kimono Girls, and
   the Dragon Shrine quiz.
5. **Ice**: item balls on ice maps are treated as walls, though they stop a
   slide only until picked up. That changes no warp-to-warp reach on any ice
   map (ADR 0011).
6. **Time and weekdays are ignored**: the S.S. Aqua schedule, weekday NPCs and the
   Bug Contest. The player is assumed able to wait.
7. **Ecruteak Gym** is closed (row 16 across the entrance) until the beasts run.
   On the cart the on-entry scene sends you out, and that is a forced edge.
8. **Tin Tower**: the Rainbow Wing is granted at the Suicune battle (Clear Bell).
   Ho-Oh, Lugia, Celebi, the Ruins puzzles and the Safari Zone are not key areas.
9. **Elite Four** is one key area at Will's room. The chain behind it stays
   vanilla. The league does not check badges on the cart, so neither does the
   logic. Only the Victory Road Gate does.
10. **Goldenrod Dept. Store B1F**: only the card-key box clearing is modelled. The
   weekday box layouts stay closed, which is conservative.
11. **Not travel edges**: Fly, Dig, Escape Rope and Teleport. Blacking out and Fly
    count only as ways back in the anti-strand check.
12. **Data**: the layout is computed from whatever map data the engine holds.
    The offline proof is against the vanilla cache, so a mod that edits maps
    changes the layout for a seed.
13. **Crystal only**: on Gold or Silver the mod leaves warps vanilla.

## Adding a requirement

1. Find the gate in `~/re/pokecrystal/maps/<Map>.asm`: the `object_event` with
   its flag, the `coord_event` script that pushes the player back, or the
   `changeblock` in a `MAPCALLBACK_TILES`.
2. Get the cells: `luajit tools/inspect.lua map MAP_ID` lists warps, objects
   (with flag names), coord events and regions. `luajit tools/inspect.lua grid
   MAP_ID` draws the regions.
3. Add an `obstacle(...)`, a patch or a key area to `mod/logic/catalog.lua`,
   with a comment naming the script.
4. A script `warp` the hook never sees goes in `scriptEdges` (if the player
   chooses it) or `forcedEdges` (if it just happens).
5. Run `luajit tools/audit.lua` (objects and coord events that split a map's
   exits and the catalog does not cover) and `tests/run.sh`. The vanilla
   calibration must still reach Red with every key area; if it does not,
   `luajit tools/seed.lua --vanilla` shows which key area is missing and why.
