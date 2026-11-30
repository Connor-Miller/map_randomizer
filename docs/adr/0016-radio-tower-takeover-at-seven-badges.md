# 0016 — The Radio Tower takeover at any 7 badges

## Context

Full 4242 (restart segment 2): the dead-end hint never warned that a win
would start the takeover, and the Rocket at Goldenrod (16,23) later stood in
`heal`'s way. The checkpoint files (read offline) show
EVENT_GOLDENROD_CITY_ROCKET_TAKEOVER cleared at Morty, the 6th badge in
total, and EVENT_RADIO_TOWER_ROCKET_TAKEOVER cleared at **Falkner**, the 7th
in total with only 3 Johto badges.

The cart: after the badge, seven gym leaders' scripts (Falkner, Bugsy,
Whitney, Morty, Chuck, Jasmine, Pryce; not Clair) run `readvar VAR_BADGES`
and `ifequal 7` → `RadioTowerRocketsScript`, `ifequal 6` →
`GoldenrodRocketsScript`. VAR_BADGES counts both badge bytes, Johto and
Kanto (gen1recomp `World` VAR.BADGES, CountSetBits over wBadges).

The logic said TAKEOVER = 7 Johto badges. That was wrong twice:

- the count is all 16 badges, so with Kanto gyms early the takeover comes
  sooner than the logic thought (the hint's blind spot);
- it is `ifequal`, run only by those seven scripts, so when the 7th badge is
  a Kanto leader's or Clair's the takeover never starts. Then the Radio Tower
  cannot be cleared, Blackthorn's super nerd never leaves the gym door
  (`CLEARED_RADIO_TOWER`), and Clair is out of reach: a softlock the strand
  proof cannot see, since it depends on the order the player takes badges.

## Decision

- **A guard in the mod (`mod/takeover.lua`).** Whenever 7 or more badges
  are held (Johto and Kanto) and the takeover is not set up, the mod makes
  `RadioTowerRocketsScript`'s changes itself, transcribed from pokecrystal
  (no ROM bytes): `setflag ENGINE_ROCKETS_IN_RADIO_TOWER`, `setevent
  EVENT_GOLDENROD_CITY_CIVILIANS`, `setevent
  EVENT_RADIO_TOWER_BLACKBELT_BLOCKS_STAIRS`, `clearevent
  EVENT_RADIO_TOWER_ROCKET_TAKEOVER`, `clearevent
  EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER`, `setevent
  EVENT_MAHOGANY_TOWN_POKEFAN_M_BLOCKS_EAST`, `specialphonecall
  SPECIALCALL_WEIRDBROADCAST`, `setmapscene MAHOGANY_TOWN, 1`. Then the
  people on the current map are rebuilt.
  - **Set up** means `ENGINE_ROCKETS_IN_RADIO_TOWER` set, or the Rockets'
    flag clear (InitializeEventsScript sets it, the takeover clears it), or
    `EVENT_CLEARED_RADIO_TOWER`.
  - **When:** every `flag.changed`, map entry and save load. A badge is an
    engine flag and emits nothing, so a Kanto 7th takes effect at the next
    event (leaving the gym at the latest), long before Goldenrod. A save
    already stuck repairs itself on load.
  - **No-op on a vanilla 7th.** When a takeover gym's win is the 7th, the
    cart's script runs it, and its first write is the engine flag, so every
    check inside it (each `setevent` emits `flag.changed`) finds it set up.
    Repeated checks find it set up too.
- **The logic:** `TAKEOVER = { count = ALL, n = 7 }`, 7 or more badges in
  any mix. With the guard this holds for any order. In the johto scope
  Kanto's badges are out of reach, so it is the 7th Johto badge as before.
- **The exactly-6 Goldenrod Rockets** (`GoldenrodRocketsScript`, the Rockets
  at (28,20) and (8,15), EVENT_GOLDENROD_CITY_ROCKET_TAKEOVER) are left
  alone: no catalog gate uses them, and as walls they split no region of
  Goldenrod (25 regions either way).
- **The hint (ADR 0015)** uses the same rule: its held state derives
  TAKEOVER from any 7 badges, and reads the takeover live
  (`ENGINE_ROCKETS_IN_RADIO_TOWER`, or the Rockets' flag clear), so it never
  warns once the takeover has started. Any gym whose badge would be the 7th
  can now carry the warning, Kanto's included.
- `LOGIC_VERSION` 2026-11-30.13. `exports.takeoverGuard = { fired, on,
  badges }`.

## Consequences

- **Johto unchanged:** on seeds 1–200, the old and new rule give the same
  layout and verdict for every seed (39.5%); johto 4242 still derives 4242.
- **Full changes:** every layout differs (the shuffle's state differs), 62
  of 200 verdicts flip, the pass rate is 47.0% (46.0% under the old rule),
  78 ms an attempt, 0.22 s a seed. Full 4242 now derives 3668344229.
- **Tests:** `tests/engine_takeover_test.lua` (real mod.world flag reads and
  writes over the engine's gen2 Events): six badges do nothing; a Kanto 7th
  makes all the script's changes and refreshes people; it stays idempotent;
  a vanilla Pryce 7th, replayed in the script's order, leaves the guard
  silent; a stuck nine-badge save repairs on load; a cleared tower stays
  cleared. `tests/qol_test.lua`: in full, a Kanto 7th starts TAKEOVER in the
  hint's model; the live flag counts as started and no win starts it again;
  in johto, Pryce's win as the 7th Johto badge starts it and as the 6th
  does not.
