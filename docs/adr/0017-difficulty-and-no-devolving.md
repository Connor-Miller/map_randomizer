# 0017 — Difficulty (Easy, Medium, Hard) and no devolving

Date: 2026-12-01 · Status: accepted

## Context

- Level scaling (ADR 0008) fits every battle to the badges held, on one
  curve. A player who keeps the team at the level cap (the SUPER CANDY, ADR
  0012) out-levels that curve by a wide margin, and the user wanted harder
  settings for exactly that player.
- Scaling a team down used to devolve it (a Lv 8 Feraligatr became a
  Totodile). The user decided against that.

## Decision

### No devolving

`Scaling.fitSpecies` only evolves upward (a single level evolution that is
due); it never devolves, on any difficulty: wild, fishing and trainer
Pokemon keep their species at any level. Moves are still rebuilt for the
level (`Scaling.movesFor`). The rival's badge-based team (ADR 0008
amendment) is unchanged: it picks earlier members by evolution line and
fields the earlier team's own species, so the Ghost rule still holds.

### The option

`difficulty`: `easy` (default), `medium`, `hard`, label DIFFICULTY in the
MODS manager, read live at every battle like `scaling`. Easy is ADR 0008's
curve. Medium and Hard need LEVEL SCALING on (with it off every battle is
vanilla); they read the cap whether or not LEVEL CAP is on, since the
option only decides whether the player's EXP stops there.

### The window (`Scaling.difficultyWindow`)

Every enemy Pokemon (wild rolls, fishing, static battles, trainers) is
measured against two numbers:

- **cap**: the level cap now (`Scaling.levelCap`, ADR 0012). Once nothing is
  next (johto after Lance, full after Red) the last cap stands.
- **previous cap** (`Scaling.previousCap`): the cap one step of progress
  back: one gym fewer in a gym stage, one Elite Four member fewer in the
  league; after the league (full) one Kanto gym fewer, or Lance at 8 badges.
  None at 0 badges.

| | Medium | Hard |
|---|---|---|
| window | previous cap + 1 .. cap (none at 0 badges: plays as Easy) | cap - 2 .. cap |
| wild, fishing | a roll under the floor lands in floor .. floor + 2 (never over the cap) | cap - 2 .. cap |
| static | lifted to the floor | a legendary at the cap, anything else one under |
| trainers | if the lowest member is under the floor, the team goes up by the difference, each member stopping at the cap (never below its Easy level) | the ace at the cap (major battle) or one under (anyone else), every member within 2 of the cap |
| major battles | as trainers | 4 Pokemon at 0-3 badges, 5 at 4-7, 6 from 8 (a bigger team keeps its size) |

Examples (full scope): Medium at 2 badges is 17..20 (Bugsy's 16 + 1 to
Whitney's 20); Hard at 0 badges is 7..9. Medium at 5 badges was everything
at 31 (Chuck 30, Pryce 31); ADR 0019 stretched the caps, so it is 31..34.

### Hard's major battles (`Scaling.padTeam`)

Major battles are the ones the cap measures and the rival
(`Scaling.isMajor`): the 16 gym leaders, the Elite Four, Lance and Red, and
the rival (user decision, 2026-12-01; the Rocket executives are not
included). An extra member is one Pokemon line the team does not have yet,
at the cap - 1, with the default moves for its level:

- **the rival**: the lines of his final team (`RIVAL2_2_<starter>`), in its
  order;
- **anyone else**: lines of the team's types, most shared first (a tie goes
  to a type other than Normal, so Falkner's Normal/Flying birds are Flying);
  when one type runs out the next is used (Clair's Dragons run out at
  once). A line qualifies once a form of that type is natural at that
  level (`Scaling.firstLevel`), and each slot is picked by a hash of the
  trainer and the slot, so a fight always fields the same team.
- **The extra member's form** (`Scaling.grownForm`): from the first form,
  every evolution natural by its level is taken: a level or stat evolution
  at its level; an item, trade or happiness one from Lv 25. A branch is
  picked by the same hash (a Lv 30 Tyrogue is a Hitmon).
- **Never picked**: a legendary or Unown. While the cap is under 13, no
  Ghost either: below that level a Normal-only starter has nothing that hits
  one (ADR 0008 amendment).

The `trainer.party` hook appends the extra members as new records (the API
3 boundary builds them from species, level and moves), at full HP like the
scaled ones. `exports.lastPadded` records the last fight padded.

### Exports for the bridge

`exports.scaling.difficulty`, `exports.scaling.window` (`{ mode, cap,
floor }`, nil on Easy) and `exports.scaling.band` (the wild band now), all
refreshed with the level cap and at every battle. `Scaling.preview` and
`Scaling.wildBand` take the window as an optional last argument. The bridge's
`level_band`, trainer levels and forced static levels use it; a trainer
preview does not list Hard's extra members.

## Consequences

- **Tested headless**: `logic_test` covers the windows (every badge count,
  league stage and scope has floor <= cap), wild, static and trainer levels
  on each difficulty, Falkner's extra Flying members, every gym leader and
  league member reaching their size at every badge count without a
  legendary, and the rival's Ghost rule with Hard's extras.
  `engine_scaling_test`, through the real hook dispatch at 0 badges on
  Hard: the Mt. Moon rival fields 4 (Totodile 9, Sneasel, Zubat, Magnemite
  8), Falkner fields 4, wild rolls land in 7..9, and the static Suicune is
  Lv 9.
- **Seen in game** (seed 4242, checkpoint `f4242r-19-falkner`, 6 badges,
  cap 35, Hard): Falkner announced a party of 5 and sent out Pidgeotto 33,
  Pidgeotto, then the extra Murkrow and Gyarados, which fought normally. The
  bridge's `level_band` read 33..35 and the gym's trainers 34.
- **Risk the player takes on Hard.** The seed logic proves access, not
  battles. With LEVEL CAP on, a re-arming rival scene at a shuffled exit
  (Mt. Moon at 0 badges) is four Pokemon at Lv 7-9 against a team held at
  9. It is winnable (no Ghost), but it is hard by design.
