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
