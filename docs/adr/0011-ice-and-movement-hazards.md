# 0011 — Ice slides with stoppers that come and go; a movement-hazard audit

Date: 2026-11-29 · Status: accepted

## Context

- **Segment 4 hit a logic gap.** The johto-12345 run (segment 4) found that
  the logic counted Ice Path B2F (Mahogany side) from the B1F ladder (17,1) to
  the B3F ladder (9,11) as walkable, and every planned route out of Route 42
  went that way. On the cart that floor is sliding ice. Its four boulders
  (SPRITEMOVEDATA_STILL, script "it won't budge") are hidden until the
  matching Ice Path B1F boulder is pushed down a hole (B1F stone table:
  `clearevent EVENT_BOULDER_IN_ICE_PATH_<n>A`). Without them there is no slide
  from the top to (9,11).
- **The ice model that was already there.**
  - A step onto ice slid until the next step was refused.
  - Objects on ice maps were walls.
  - Every SPRITE_BOULDER was a Strength obstacle.

  So the four B2F boulders counted as always there (they stopped slides), and
  as pushable with Strength (a route could pass through their cells). Both
  are wrong.
- **Blackthorn Gym's bridges** opened with Strength alone. On the cart each
  1F bridge is a particular 2F boulder pushed down a particular hole
  (BlackthornGym2F stone table). The gym's doors are shuffled, so reaching 2F
  is a separate requirement.

## Decision

- **Ice moves are directed moves between stop cells** (`logic/regions.lua`;
  ice is COLL_ICE $23/$2b, gen1recomp `Permissions.isIce`).
  - A step onto ice runs while the cell underfoot is ice and the next step is
    allowed.
  - It ends on the first non-ice floor, in front of a wall or object, or in a
    warp tile. The step fires the warp, as the engine's forced d-pad does
    (`World:update`, CheckStandingOnIce).
  - Slides into warps are new exits of the region the slide starts from.
- **Stoppers** (`catalog.iceStoppers`) are objects on ice that come and go.
  - A move that meets one branches: it stops in front of the stopper while
    it is there (`+ICE_PATH_BOULDER_n`), or slides on through its cell while
    it is not (`{ none = ... }`). Before a boulder falls, a slide over its
    cell is real.
  - The tag `cond:+A&-B` becomes the requirement `{ "A", { none = "B" } }`.
  - A step into a stopper cell is blocked while the stopper is there, and is
    a step onto ice while it is not.
- **Boulders that change another floor are key areas.** Each one, at the
  boulder's own cell, needs Strength and grants the name the floor below
  needs. The push is assumed solvable.
  - `ICE_PATH_BOULDER_1..4` on Ice Path B1F;
  - `BLACKTHORN_BOULDER_1..3` on Blackthorn Gym 2F, which now gate the 1F
    bridge patches.
- **Only real Strength boulders are pushable.** The Strength rule now applies
  only to SPRITEMOVEDATA_STRENGTH_BOULDER ($19) objects (`objectRules.movement`).
- **Item balls on ice stay walls.** Taking one changes no warp-to-warp reach
  on any ice map (checked by building each floor with and without them).
- **Drivers:**
  - `logic/ice.lua`: `Ice.maps(world)`, `Ice.moves(world, map, x, y, has?)`
    (each press: where it ends, or the warp it fires, and what it needs), and
    `Ice.route(world, map, from, to, has)` (fewest presses, to a cell or
    `{ warp = i }`).
  - Each map's region info also carries `movesFrom(x, y)`.

### Movement-hazard audit (from the collision bytes of every map)

| Hazard | Where | Modelled |
|---|---|---|
| Ice $23/$2b | Ice Path 1F, B1F, B2F both sides; Mahogany Gym | Yes. Slides between stop cells. Trainers and Pryce are walls. Ice Path B2F's boulders are stoppers. Slides into warps fire them. |
| Spinner tiles | none in Crystal (Gen 2 has none) | n/a |
| Currents $3x (forced moves) | none in Crystal's maps (no $30–$3b except waterfall $33) | The code handles them as one-way water moves. |
| Waterfalls $33 | Tohjo Falls, Mt. Mortar outside, Whirl Islands B2F, Silver Cave 2 | Yes. Down is free, climbing needs WATERFALL. |
| Whirlpools $24/$2c | Whirl Islands (Route 41), Route 27, Dragon's Den B1F | Yes. Entering from water needs WHIRLPOOL. |
| Rocket Base B1F trap floors | coord events: exploding traps, security cameras | No movement. Forced battles (ADR 0010); cameras call grunts. |
| Rocket Base B2F push-backs | coord events while the Electrodes stand | They keep you in the generator area, where the key area is. Not a strand. |
| Blackthorn Gym boulders | 2F boulders 1–3 fall to 1F bridges | Yes, now. 2F key areas per boulder; bridges need them. |
| Ice Path B1F → B2F boulders | B1F holes, B2F stoppers | Yes, now (above). |
| Other Strength boulders | Burned Tower, Cianwood Gym, Mt. Mortar, Slowpoke Well, Union Cave, Whirl Islands, Blackthorn 2F | Yes. A boulder cell needs Strength (the push is assumed solvable). |

## Consequences

- **Layouts change.** `LOGIC_VERSION` is `2026-11-29.6`. Johto 12345 still
  derives 12345, but its door pairs differ; full 12345 now derives
  2654448106. Saved layouts are kept (ADR 0007).
- **Calibration:** vanilla still strands 0 in both scopes (full 33 spheres,
  johto 24).
- **Pass rates** over seeds 1–200:

  | Scope | Before | After |
  |---|---|---|
  | full | 56.7% | 63.1% |
  | johto | 38.6% | 29.6% |

  The johto drop comes from the stricter Ice Path and Blackthorn
  requirements.
- **Seen in game** (Ice Path B2F Mahogany side, teleported to (10,11)):
  - up slid to (10,0), as `Ice.moves` said;
  - two rights ended at (17,0). That fits the modelled slide to (16,0) plus
    one step, but a first press that only turned the player would also land
    there, so this one is not conclusive;
  - down (a turn, then a step) fired warp 1, onto Route 42 per the layout.

  The stopper branch is covered headless only.
