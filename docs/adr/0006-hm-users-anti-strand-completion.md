# 0006 — HM users, rejecting stranding seeds, and completion

Date: 2026-11-28 · Status: accepted

## Decision

### A field move needs a Pokémon that can learn it

`CUT`, `SURF`, `STRENGTH`, `WHIRLPOOL`, `WATERFALL`, `ROCK_SMASH` and `FLY` each need three things:

- the HM (or TM08);
- the badge (Rock Smash has none);
- `HM_USER_<MOVE>`.

`HM_USER_<MOVE>` holds in either of two cases:

- every starter's family learns the move. The player may pick any of the three, so the rule takes the intersection. A family is the species plus its level, stat and happiness evolutions. With that rule, CUT, ROCK_SMASH and STRENGTH qualify.
- `CAN_CATCH` (Poké Balls and a party) holds and a reachable encounter has a species whose family learns the move.

Poké Balls (`BALLS`) come from two places:

- Elm's aide, after the Mystery Egg (`giveitem POKE_BALL, 5`);
- any reachable mart that stocks a ball. Cherrygrove stocks them only after the egg. Mahogany's Rocket shop sells them until Lance arrives.

Money is assumed. Encounters are built at runtime from the player's own `encounters` and `pokemon` tables:

- **grass**: regions with an encounter tile. In CAVE/DUNGEON maps that is every land region, because `CanEncounterWildMon` skips the grass check there.
- **surfing**: the map's water regions.
- **fishing**: water regions and the shore beside them, gated by OLD_ROD, GOOD_ROD or SUPER_ROD. These are optional key areas.

Time of day is ignored (all slots count), and gift Pokémon are not used. Marts, rods and encounter sources are *optional* key areas: the sweep collects them, but a beatable seed never has to visit them.

### Seeds that can strand the player are rejected

`beatable()` runs `logic/strand.lua` on every layout that passes the sweep and rejects any layout that fails. The rule:

- **necessary(n)**: the names x such that region n is unreachable when x is never granted or derived. This is the sweep's collection fixpoint without x, with every `{ none = … }` gate open. It over-approximates reach, so any player standing at n holds all of necessary(n).
- **Safe regions** are grown to a fixpoint. The seed set is the regions that get back to the start under initial + necessary(n), closed under derived capabilities. A region gets back by walking (with `none` gates shut where a player could be inside their window), by **blacking out** (it has wild battles and the player has a party, so they respawn at a Center they healed at or at home), or by **Fly** (outdoors with FLY, to New Bark). After that, a region is safe if it reaches a safe region under its names. It is also safe if, for every used edge a→n into it, it reaches a or a safe region under necessary(a) ∪ necessary(n) ∪ the names that edge's requirement definitely needs.
- **Forced moves** that bypass the hook are checked from their landing, under the source's names: the Slowpoke Well ride to Kurt's house, the closed Ecruteak Gym's warp to the city, and the Hall of Fame trip home.
- **The seed is rejected** if any reached region is unsafe.

**Soundness:** induct over the player's history. A step into a safe region is covered, because anyone there holds its necessary names and its own guarantee applies. A step a→n covered by the edge rule can be walked back with the state the player held then, and states only grow. A blackout or Fly lands where the player has been before.

**Limits:**

- The rule is conservative when the way back needs one of several alternatives that no single name pins down.
- Escape Rope, Dig and Teleport are not counted.
- A `none` gate the player re-crosses later (the Goldenrod Rockets during the takeover) is only checked for regions that can be occupied while it is shut.

Pocket rooms (Pokémon Center 2F and the link rooms, the Battle Tower rooms, the Fast Ship) hold no key area and are left the way you came, so the logic never enters them. That also means the shared `POKECENTER_2F` can never act as a teleport between Centers.

### Completion is measured, not gated

The logic does not require badges before the league or Red, because the cart doesn't (past the Victory Road Gate). A **complete** run has beaten, in any order, all 16 gym leaders, Will, Koga, Bruno, Karen, Champion Lance and Red. `mod/logic/completion.lua` lists them with the pret flag each winning script sets.

`EVENT_BEAT_RED` does **not** exist in pret (ADR 0002 named it). Red's script ends with `disappear SILVERCAVEROOM3_RED`, which sets `EVENT_RED_IN_MT_SILVER`. That flag is set at a new game and cleared at the Hall of Fame, so "Red beaten" means it is set after `EVENT_BEAT_ELITE_FOUR`.

The mod publishes the list as `exports.completion` and adds a **GOALS** row to the start menu. Choosing it opens the native message window (a `text` script row) when the menu closes, with counts by region and the next leader.

## Consequences

- Vanilla calibration: 24 spheres, 64/64 key areas, 0 strandings.
- On 200 seeds, the sweep alone passes 66% at about 16 ms per attempt. With the anti-strand check, 64% pass at about 76 ms per attempt. The check costs about 60 ms per attempt that reaches it.
- The HM-user rule rarely changes beatability (2 of 1,500 seeds flipped). It does push progression later: 472 of 1,500 seeds changed sphere counts.

## Amendment (2026-11-29): completion is sticky

- **Why:** the league's flags do not stay set. `IndigoPlateauPokecenter1FPrepareElite4Callback` (MAPCALLBACK_NEWMAP, every entry to the Center, a whiteout landing there included) clears `EVENT_BEAT_ELITE_4_WILL/KOGA/BRUNO/KAREN` and `EVENT_BEAT_CHAMPION_LANCE`. That is how the league is fought again. `EVENT_BEAT_ELITE_FOUR` (set in HallOfFame.asm) and the 16 leaders' flags are never cleared.
- **Decision:** an item counts once its flags have held at least once.
  - The mod checks on every `flag.changed` that sets a flag. Every script `setevent` comes through gen2 `Events:set`, and the check is 22 flag reads.
  - It also checks on save load and creation, and when GOALS opens.
  - It adds new items to the per-save record `completed = { [id] = true }` (`Completion.record`).
  - `exports.completed` lists the ids. `Completion.evaluate(getFlag, scope, stored)` ORs the record with the live flags, and the GOALS row uses it.
  - Without `stored`, `evaluate` behaves as before.
- **Not covered:** a save that beat the league and was then reset before this build has no record, so those items count only while their flags hold. The flags come back when the league is beaten again.

## Amendment (2026-11-29): per-edge proofs are not targets

- **The bug.** Johto 4242 (the restart) softlocked in Blackthorn Gym 1F.
  - The player took 2F's one-way hole (8,7) with no boulders down, into a 1F pocket.
  - The pocket's only door leads to the Dance Theater. It has no wild cells, and no trainer can be reached.
- **Why the proof passed it.** The fixpoint let any region reach any "safe" region, including ones the per-edge rule proved.
  - The Dance Theater was safe by the per-edge rule: it can walk back into the pocket it was entered from.
  - The pocket was then safe because it reached the theater.
  - The per-edge proof only guarantees a way back to the predecessor, and the predecessor here was the pocket itself, so the argument went in a circle.
- **The fix.**
  - `strand.lua` keeps an `abs` set: the start, plus every region that walks, flies or blacks out home, or reaches another `abs` region.
  - Only `abs` regions are targets, both for `canReach` and for the per-edge rule's fallback (alongside the edge's own source).
  - Per-edge regions still count as safe for themselves.
- **Effect.**
  - A minimal four-region test of this shape was accepted before and is rejected now.
  - The run's stored layout (built under .9) now shows 5 strandings: the Blackthorn pocket and four other two-region pockets.
- **Refinement.** A region the per-edge rule proves becomes `abs` when every way in leads home, not merely back to the source.
- **Blackthorn Gym's stairs stay vanilla.** The 2F holes were the most common trap.
- **Cost.** Pass rates over seeds 1–200 (full: 1–100):

  | Scope | Before | After |
  |---|---|---|
  | full | 63.9% | 4.4% |
  | johto | 34.4% | 4.1% |

  The old rule hid one-way entries into areas that cannot get home under the names any player there must hold. The commonest left are Wise Trio's (7,4) arrival, the Mahogany Mart stairs from the Rocket Base, Tin Tower 1F from 2F, the Ruins drop, Route 27 and Olivine Lighthouse's holes. A search now takes about 25 attempts: about 1 s for johto and 3 s for full.
- `LOGIC_VERSION` is 2026-11-29.10.

## Amendment (2026-11-29): frontier lookahead and vanilla trap doors

- **Why the rates fell.** Of the attempts that failed, two in three never
  reached the goal at all. Instrumenting `Shuffle.run` showed every one of
  them had run out of usable open doors while islands were left: each open
  door sat behind a requirement whose item was in an island not yet placed.
  No accepted seed had ever gone through that state. The rest failed the
  strand proof, mostly at a handful of one-way pockets.
- **Construction (`logic/shuffle.lua`).** While the usable open doors are
  `Shuffle.LOW` (3) or fewer, the next island is one that keeps the frontier
  open under the state so far: arriving through the drawn door, a walk inside
  it reaches another of its doors usable now (or, failing that, a key area
  that grants something new). Only then the old free-edge `continues` rule,
  then any island. Measured on johto, threshold 1 gave 8.7%, 3 gave 21.7%, 5
  gave 18.7%, and "always" 5.3% (it crowds the dead ends into the leftover
  pairing).
- **Trap doors kept vanilla (`catalog.fixedDoors`, `catalog.fixedGroups`).**
  Each one was a top strand-proof failure, a one-door pocket reached over a
  ledge, a hole or a conditional walk:
  - groups (`fixedGroups`: a door between two maps of the group stays
    vanilla; the group's entrances are still shuffled): Olivine Lighthouse
    (the 3F–5F holes), the Team Rocket Base (B1F's stairs up to Mahogany Mart
    open only from below), Tin Tower (its one-way floors);
  - Route 27's ledge pocket at the Tohjo Falls door (`ROUTE_27#2`);
  - Goldenrod's takeover pockets (Bill's family, the flower shop, the PP
    house, the Game Corner and the Underground's south stairs:
    `GOLDENROD_CITY#4/#6/#7/#10/#14`);
  - the Underground's locked door, one-way from the switch-room side
    (`GOLDENROD_UNDERGROUND#6`);
  - the Ruins' east ledge pockets (`RUINS_OF_ALPH_OUTSIDE#3/#4`).
  Tried and dropped: Wise Trio's room's doors. Fixing #3 did not move the
  rate, and fixing #1 cut johto to 11%.
- **The proof is unchanged.** Every accepted seed still passes the full
  sweep and the full strand proof; the return-home key item is not counted.
- **Pass rates (`Seed.try` on seeds 1–200, hm_free on):**

  | Scope | .10 | .11 | per attempt | `Seed.beatable`, 40 inputs |
  |---|---|---|---|---|
  | johto | 4.1% | 39.5% | 39 ms | 2.65 attempts, 0.15 s |
  | full | 4.4% | 52.5% | 81 ms | 2.27 attempts, 0.23 s |

  The commonest failures left: Wise Trio's room (r1 entered from r3), the
  league not reached, and Goldenrod's r19 takeover pocket.
- `LOGIC_VERSION` is 2026-11-29.11.
- **.12 (big objects, `docs/logic.md`):** Vermilion's Snorlax now gates its
  whole 2x2 footprint. Seeds 1–200: johto 39.5% (44 ms an attempt, 0.16 s a
  seed), full 46.0% (86 ms, 0.33 s). Full drops from 52.5% because west
  Vermilion no longer opens from Route 11's edge.

## Amendment (2026-11-30): Red counts only when he is beaten

- **The bug.** RED was "EVENT_RED_IN_MT_SILVER and EVENT_BEAT_ELITE_FOUR".
  InitializeEventsScript sets the first at a new game, and HallOfFame.asm sets
  EVENT_BEAT_ELITE_FOUR *before* it clears EVENT_RED_IN_MT_SILVER. The sticky
  record reads the flags on every set, so it took RED inside the Hall of Fame
  (full 4242, every checkpoint from `f4242r-32`). With RED recorded,
  `Scaling.levelCap(16, 6)` is nil: no cap, the Super Candy refused, and Red's
  L73-81 team met an L60 party. A run could also read complete too early.
- **Decision.** RED is an `event` item (`completion.lua`). It is never read
  off the flags as they stand (not by `evaluate`, not by `record`, not when a
  save's flags seed the record). It is recorded only on the transition:
  EVENT_RED_IN_MT_SILVER going from clear to set (a `flag.changed` set) while
  EVENT_BEAT_ELITE_FOUR is set and the player stands in SILVER_CAVE_ROOM_3
  (`Completion.transition`). The mod notes the flag's value on every
  `flag.changed`, map entry and save load, so "was clear" is known. Of the 22
  flags only EVENT_RED_IN_MT_SILVER is set by InitializeEventsScript (checked
  against the cart's initial events), so no other item has the pattern.
- **Repair rule (`Completion.repair`, every sync).** A RED record an older
  build wrote (`true`) is dropped when the flags contradict it. Red beaten
  means EVENT_BEAT_ELITE_FOUR (never cleared) and EVENT_RED_IN_MT_SILVER (set
  by his `disappear`) are both set; after the Hall of Fame, the flag clear
  means Red is standing in Silver Cave. Records this build writes are
  `"event"` and are never dropped: a league rematch's Hall of Fame clears the
  flag again (Red comes back for a rematch), and he stays beaten once. The
  one case it gets wrong: an older build's genuine Red win followed by a
  league rematch, which drops RED until he is beaten again.
- **The bridge.** `exports.completed` is a list of ids; `Completion.evaluate`
  now reads a record given as a set or a list, so `get_progress` keeps the
  league after an Indigo Plateau Center heal.
- **Checked live** (bridge on 8812, `f4242r-50-resume-red-blocked`, full,
  seed 4242, level cap, scaling, markers and hm_free on): the load logged
  "dropped RED", progress read 21/22 with RED not done, `level_cap` 81, and
  the Super Candy raised all six (L60-67) to L81. `LOGIC_VERSION` unchanged
  (completion is not layout logic).
