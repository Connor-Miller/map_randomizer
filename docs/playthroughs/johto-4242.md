# Johto playthrough, seed 4242 (clean end-to-end run)

A clean replay after the seed 12345 run (`johto-12345.md`), whose verdict was
muddied by tools and logic changing mid-run. This run is frozen: the mod,
logic and tools stay at one commit for the whole run, and a bug that blocks
the player is logged and ends the segment rather than being patched mid-run.

- **Scope** `johto` (goal Champion Lance, 13 battles in any order).
- **Seed** input 4242, derived 4242 (attempt 1); 12 spheres, 0 strandings.
  Spoiler: `luajit tools/seed.lua 4242 --scope johto --doors`.
- **Options** LEVEL SCALING on, LEVEL CAP on, NPC MARKERS on. The Super Candy
  is in the bag from the start.
- **Frozen at** the commit named in Segment 1.
- **Rules** no `debug_teleport`, `debug_party` or `debug_map`; no data or
  flag edits. Checkpoints are named `j4242-<nn>-<label>`.
