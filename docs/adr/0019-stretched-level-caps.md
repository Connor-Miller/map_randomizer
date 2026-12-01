# 0019 — Stretched level caps

Date: 2026-12-01 · Status: accepted

## Context

The level cap (ADR 0012) and every difficulty (ADR 0017) step through the
gym and league aces (ADR 0008). Taken from vanilla, several required fights
in a row were one level apart: the 5th and 6th gyms (Chuck 30, Pryce 31),
Bruno 46 and Karen 47, and after the league the Kanto caps 56, 57, 58, 59,
60. A step of one level gives the player almost nothing to grow into, and
on Medium (previous cap + 1 .. cap) it squeezed everything onto one level
(all of 5 badges at Lv 31). The user asked for the caps to be stretched
on all three difficulties, with Pryce's more than one level over Chuck's.

## Decision

No two required fights in a row are less than 2 levels apart.

| nth gym fought | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| ace (was) | 9 | 16 | 20 | 25 | 30 | 34 (31) | 37 (35) | 40 |

| | Will | Koga | Bruno | Karen | Lance |
|---|---|---|---|---|---|
| at 8 badges | 42 | 44 | 46 | 48 (47) | 50 |

| nth gym fought | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 |
|---|---|---|---|---|---|---|---|---|
| ace (was) | 42 (41) | 44 | 46 | 48 (47) | 50 (48) | 52 (49) | 54 (50) | 58 |

- `Scaling.GYM_ACES` and `Scaling.LEAGUE.KAREN` (+8, was +7) change; the
  anchors stay vanilla: Falkner 9, Clair 40, the league's 42/44/46/50 at 8
  badges, Blue 58, Red 81.
- After the league the cap follows Lance's ace at the badges held (+10),
  so the full game's Kanto caps are now 50, 52, 54 ... 64 (were 50, 51,
  54, 56, 57, 58, 59, 60), then Red 81.
- Because "the 6th gym" is whichever gym is fought sixth, Pryce is 34 only
  when he is the sixth; the step is what matters.
- This moves Easy too: the 6th and 7th gyms, Karen and the Kanto leaders are
  up to 4 levels higher; the wild curve (`Scaling.CURVE`) is unchanged and
  stays under every ace.

## Consequences

- Medium's window at 5 badges is 31..34 (was all 31); Hard's 32..34.
- `logic_test` checks that every new cap in both scopes is at least 2 over
  the last (the stage between Lance and the 9th gym keeps Lance's cap).
- The jump from the 16th gym's cap (64) to Red (81) stays; Red is vanilla.
- Saves carry over: the cap is read live, so a save between the 5th and
  7th gyms simply gets the higher cap.
