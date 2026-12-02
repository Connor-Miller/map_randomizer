# 0020 — The Azalea well Rocket, Kurt or no Kurt

Date: 2026-12-01 · Status: accepted

## Context

The Rocket at Azalea Town (31,9) stands in front of a door until
EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET is set (AzaleaTown.asm, his object's
hide flag). Only Kurt1 sets it (KurtsHouse.asm), and only when the player
talks to Kurt while the well is still occupied: once
EVENT_CLEARED_SLOWPOKE_WELL holds, Kurt goes straight to the Lure Ball and
the Rocket never leaves.

In vanilla the well cannot be reached before Kurt. With shuffled doors it
can: the AI run on johto seed 303 (`docs/playthroughs/johto-303.md`,
checkpoint `j303-20-blocked-kurt`) cleared the well from Ice Path, then
found the Rocket for good in front of the only way to the Burned Tower,
and so the beasts, Morty, the FOG badge, SURF and the League. The logic had
the Rocket open on KURT_TALKED, which it treated as always available.

## Decision

- **Guard** (`mod/orderguards.lua`, rule `well_rocket`, the ADR 0016 pattern): whenever the well
  is cleared and the Rocket's flag is not set, the mod sets it, as Kurt
  would have, and refreshes the people on the map. Checked on every
  `flag.changed`, map entry and save load, so a save already stuck (like
  seed 303's) repairs itself. `exports.orderGuards.well_rocket = { fired, on }`.
- **Logic**: the obstacle needs `WELL_ROCKET_GONE`, derived as KURT_TALKED
  or CLEARED_SLOWPOKE_WELL. A derived name, not an inline `any`, so the
  strand check can pin it as one necessary name (an inline `any` dropped the
  johto pass rate under the test floor). LOGIC_VERSION 2026-12-01.14.

## Consequences

- Seeds derive different layouts (e.g. johto 303 now derives 1013904529).
  Saves keep their stored layout; the guard unblocks them.
- Tested: `logic_test` (either name opens the Rocket, nothing else does),
  `engine_takeover_test` (the guard through the engine's events: not before
  the well, on the flag change that clears it, on map entry and on load,
  idempotent, nothing to do when Kurt already sent him).
- Other one-time story grants that depend on order are not audited by this
  change; the AI runs are the check.
