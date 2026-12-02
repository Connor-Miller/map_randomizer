# 0021 — Strength boulders that jam

Date: 2026-12-01 · Status: accepted

## Context

The logic made every Strength boulder an obstacle cell crossed with
STRENGTH from any side. On the cart a boulder moves ahead of the player and
stops against a wall, so from some sides it jams. The AI run on johto seed
101 (`docs/playthroughs/johto-101.md`, `j101-23-whirl-boulder-jammed`) was
routed into Whirl Island B1F from the north, toward Bugsy; the boulder at
(23,26) sits in a one-wide corridor and from the north can only be pushed
one cell into a corner. It clears only from the south. Fly and the RETURN
WING got the player out, but the logic counted a way that does not exist.

## Decision

`Regions.build` runs a push search for every Strength boulder obstacle
(`boulder` set by `world.lua`): for each side a player can step onto it
from, a breadth-first search over (player, boulder) positions within 7
cells asks whether the player reaches floor on another side. When not, the
step onto the boulder from that side is no edge at all.

- Other boulders, obstacles, cut trees, water and ledges count as walls, so
  it is conservative: a crossing that needs another boulder moved first
  counts as impossible. Conservative is safe for the sweep and the strand
  check (fewer ways, never a false one).
- A boulder pushed onto a pit falls and is gone.
- Maps whose boulders are pit puzzles (key areas with a `hole`: Blackthorn
  Gym 2F, Ice Path B1F) are left to the puzzle machinery.
- The result is `info.boulderBlocks` (cell key -> { [dir] = true }) on each
  map. LOGIC_VERSION 2026-12-01.15.

## Consequences

Across the full game six sides are blocked, each checked by hand: Whirl
Island B1F (23,26) from the north; Cianwood Gym (3,7) from above and below,
(5,7) and (5,1) from below (each jams against the wall or the next boulder);
Mount Mortar B1F (9,10) from the east and below; Slowpoke Well B1F (3,2)
from the west and below (both lead nowhere new). The world builds in the
same ~0.2 s. Seeds may derive different layouts.
