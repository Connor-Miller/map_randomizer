# Seed logic

How `mod/logic/` turns the player's Crystal data into a beatable, two-way door
layout, what it models, and what it does not. ADR 0002 is the goal and ADR 0005
the decisions made while building it.

## Pipeline

```
maps + tilesets ──► regions.lua (per-map regions and intra-map edges)
                ──► doors.lua   (doors, pairable or fixed, with the reason)
                ──► world.lua   (one graph: regions as nodes, fixed edges, door slots,
                                 catalog obstacles/patches/key areas/script edges)
seed ──► shuffle.lua (pairs every pairable door) ──► logic.lua (sphere sweep)
     ──► seed.lua    beatable(world, seed) → derivedSeed, layout, proof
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
| `LAND` permission | land | ledges hop two cells in their direction; ice slides until a step is refused |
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

On maps with ice, every object is a wall: trainers and Pryce stop a slide.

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

Elevators keep working in the logic: the car's 0xff door reaches every floor
that has a door into it.

The hook routes door A to its partner B's **arrival tile**: the warp that B's own
vanilla partner targets. That is the tile vanilla already lands players on, so it
is always a valid standing spot.

## Requirements catalog (`catalog.lua`)

Hand-written names, flags and coordinates from pret/pokecrystal `maps/*.asm`.
Each entry names the script it models.

- **derived capabilities**: `CUT` = HM01 + Hive, `SURF` = HM03 + Fog, `STRENGTH` =
  HM04 + Plain, `WHIRLPOOL` = HM06 + Glacier, `WATERFALL` = HM07 + Rising, `FLY` =
  HM02 + Storm, `ROCK_SMASH` = TM08 (no badge). `TAKEOVER` = any 7 Johto badges
  (the 7th badge runs `RadioTowerRocketsScript`), `EIGHT_BADGES` (Victory Road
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
- **key areas** (64): every gym leader, HM and key-item giver, and story event
  on the way to Red, Johto and Kanto. Each names its map and NPC cell and what
  it grants. `tools/seed.lua` lists them.
- **script edges**: the S.S. Aqua (Olivine ↔ Vermilion, S.S. Ticket) and the
  Magnet Train (Goldenrod ↔ Saffron, Pass + power).
- **excluded maps / fixed doors**: see Doors.

The one non-monotone gate: four Goldenrod Rockets stand in front of doors only
while the Rockets hold the Radio Tower. `{ none = "TAKEOVER" }` expresses
"before the takeover". The sweep recomputes reach every sphere, so a
temporarily closed cell is handled.

## Shuffle (`shuffle.lua`)

Islands are what is connected without any pairable door, ignoring
requirements. Crystal has 293, 131 of them one-door rooms. The layout grows
from the start's island. Each step takes an open door the player can actually
use under the state collected so far, and pairs it with a door of an unplaced
island. When only one usable door is left, the next door is drawn from those
whose island continues on free edges to another door, so a dead end never
closes the frontier. When every island is placed, the leftover doors pair at
random. Every pairable door is paired exactly once and every island is
connected to the start. About 43% of derived seeds pass the sweep; one attempt
takes about 50 ms.

## Sweep (`logic.lua`)

Sphere 0 is what is reachable from the start with nothing. Each sphere collects
every reachable key area whose requirement holds, adds its grants and the
derived capabilities, and sweeps again. It stops when a sphere collects
nothing. **Beatable** = every key area collected and the goal (`RED`, Red in
Silver Cave Room 3 after the Elite Four) among them. Requiring every key area
means a beatable seed also needs all 16 badges and Oak, even when doors bypass
the vanilla Mt. Silver gate.

`beatable(world, seed)` tries `derive(seed, 0)`, `derive(seed, 1)`, … up to 2000 and
returns the first that passes. Attempt 0 is the seed itself, so a derived seed
reproduces itself.

## Assumptions and simplifications

1. **Monotone reach.** Once reached, a region stays reachable (walk back, black
   out to a Pokémon Center, Escape Rope, Fly). One-way drops (ledges, pits,
   waterfalls going down) can leave regions that cannot walk back to the start.
   `Logic.stranded` counts them and the proof reports it: 36 in vanilla, from about
   a hundred to several hundred in shuffled seeds. It is a diagnostic, not a constraint.
2. **No battle strength.** The logic does not model levels, trainers or wild
   battles. It only requires the starter for battles. The start stays vanilla
   so the starter comes first.
3. **HM users** are assumed in the party.
4. **Puzzles assumed solvable once inside.** These are reduced to "reach it and
   have the HM": the Blackthorn Gym 2F boulders (Strength), the Ice Path and
   other boulder pushes (a boulder cell needs Strength), the Goldenrod
   underground switch puzzle (reaching the switches opens every shutter), the
   Rocket Base electrodes, the Ilex Farfetch'd herding, the Kimono Girls, and
   the Dragon Shrine quiz.
5. **Ice**: item balls on ice maps are treated as walls (they stop a slide until
   picked up).
6. **Time and weekdays are ignored**: the S.S. Aqua schedule, weekday NPCs and the
   Bug Contest. The player is assumed able to wait.
7. **Tin Tower**: the Rainbow Wing is granted at the Suicune battle (Clear Bell).
   Ho-Oh, Lugia, Celebi, the Ruins puzzles and the Safari Zone are not key areas.
8. **Elite Four** is one key area at Will's room. The chain behind it stays
   vanilla. The league does not check badges on the cart, so neither does the
   logic. Only the Victory Road Gate does.
9. **Goldenrod Dept. Store B1F**: only the card-key box clearing is modelled. The
   weekday box layouts stay closed, which is conservative.
10. **Not edges**: Fly, Dig, Escape Rope and Teleport. They never fire the hook and only
    matter through assumption 1.
11. **Data**: the layout is computed from whatever map data the engine holds.
    The offline proof is against the vanilla cache, so a mod that edits maps
    changes the layout for a seed.
12. **Crystal only**: on Gold or Silver the mod leaves warps vanilla.

## Adding a requirement

1. Find the gate in `~/re/pokecrystal/maps/<Map>.asm`: the `object_event` with
   its flag, the `coord_event` script that pushes the player back, or the
   `changeblock` in a `MAPCALLBACK_TILES`.
2. Get the cells: `luajit tools/inspect.lua map MAP_ID` lists warps, objects
   (with flag names), coord events and regions. `luajit tools/inspect.lua grid
   MAP_ID` draws the regions.
3. Add an `obstacle(...)`, a patch or a key area to `mod/logic/catalog.lua`,
   with a comment naming the script.
4. Run `luajit tools/audit.lua` (objects and coord events that split a map's
   exits and the catalog does not cover) and `tests/run.sh`. The vanilla
   calibration must still reach Red with every key area; if it does not,
   `luajit tools/seed.lua --vanilla` shows which key area is missing and why.
