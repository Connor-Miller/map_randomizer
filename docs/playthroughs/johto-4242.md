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

## Segment 1 (seed 4242, new game, frozen at 93e2d77)

1. **Result: 2 badges, then truly blocked.** `get_progress` 2/13. Launch confirmed `seed` 4242, `level_cap_on` true, `level_cap` 9 and SUPER_RARE_CANDY in the bag; `logic_version` 2026-11-29.8.
   - Starter Chikorita (`-01-starter`). Candied to L9, which taught Razor Leaf.
   - **Pryce (Glacier)**, in sphere 1 (`-02-pryce-gym`, `-03-glacierbadge`): Razor Leaf swept Seel, Seel and Swinub L9.
   - **Whitney (Plain)** (`-05`, `-06-whitney-retry`, `-07-plainbadge`): lost once to two critical Stomps and Stomp flinches. I then caught Geodude in Union Cave and won.
   - Then I cleared Slowpoke Well (`-08`), beat the Burned Tower rival and released the beasts (`-09`).
   - Losses: Whitney ×2 (one reload, one taken as a blackout). Three deliberate blackouts to escape pockets.
2. **Party at the end:** Bayleef L20 (Tackle, PoisonPowder, Razor Leaf, Reflect), Pidgeotto L20 (Tackle, Sand-Attack, Attract, Quick Attack), Geodude L20 (Tackle, Defense Curl, Rock Throw, Magnitude). All are at the cap of 20. ₽5378. **Resume from `j4242-10-blocked-switch-room`** (GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES (22,11)). Respawn is Olivine PC. The game was stopped gracefully and no `love` process is left.
3. **Calls ≈ 310:** travel 123, battle 79, dialogue 34, state 17, services 16, checkpoints 11, puzzles 2, shell 25, launch/stop 2, ToolSearch 1.
4. **Level cap:** EXP stopped at the cap ("gained 0 EXP"), and the cap rose on each badge (9→16→20). It never made a battle unwinnable. It did make Whitney's Miltank (L16, equal to the cap) a coin-flip for a Grass solo until I caught a resist. Scaling plus the cap means grinding is pointless: coverage from catches is the only lever.
   **Super Candy:** it was the best part. It took Chikorita 5→9, Pidgey 8→16, Geodude 5→16, then everyone to 20. Moves were learned (Razor Leaf, Gust/QA, Rock Throw/Magnitude), and evolutions played (Bayleef, Pidgeotto). On a fainted Geodude it gave back the level-up HP (a free revive).
   **Markers:** correct on every spot-check. Gym trainers showed `trainer` and cleared when Pryce or Whitney was beaten. Item markers (Max Ether, Calcium) cleared on pickup. Kurt was `story` and cleared after the Lure Ball. One miss: no marker on Whitney while the badge and TM45 were still pending.
5. **Bugs and friction, ranked:**
   1. **Blocker, logic: the WISE_TRIOS_ROOM coord_event (7,4)** (`WiseTriosRoom_CannotEnterTinTowerScript`) is not modelled. `catalog.lua:244` covers only the sage cells. `travel_to({key_area:"FALKNER"})` came back `interrupted` 3× and should have said `scene_loop`. This exit is the only sphere-2 way into Goldenrod City (Falkner, Mr. Pokémon, Surf, Dept Store), so the seed is not beatable in play.
   2. **Blocker, logic/tool:** the planner treats `UG_SWITCHES` as free from the Route 38 side (22,11), but the switches sit behind the shutters. `solve_puzzle()` returned `flips:[3,2,1], solved:false`, but `EVENT_SWITCH_1..3` stayed false and `walk_to(16,2)` gave `no_path`. Its `flips` claim the presses happened when they didn't.
   3. **Dead-end pockets with no warning:** the Pryce route (Mortar 1F drop → gym → Cianwood PC) gave no `warn`. Afterwards `route_to` gave a bare `unreachable` with no "black out to escape". The Whitney pocket had a warning. Blacking out an over-levelled party took about 25 calls each time.
   4. **`use_item ESCAPE_ROPE`** returned `used:0` with no text, in the gym (expected) and in Whirl Island B1F (a cave).
   5. **`level_to_cap`** errors with `busy` when a learn-move prompt or an evolution comes up. The work still happens. It has no `learn` option.
   6. **`fight` / `battle_continue`** report the trainer's "change POKéMON?" prompt as `stopped:"fainted"`. The default move ignores types (Razor Leaf into Poison and Steel).
   7. **`route_to({trainers_left})`** listed Mortar trainers that `route_to` itself says need STRENGTH and TAKEOVER.
   8. **`heal` `respawn`** echoes the *last* whiteout landing, not where the next one goes (read "home" while Olivine was already the safe Center). The unsafe-Center `warn` worked.
   9. **`travel_to`** auto-paid the Route 43 gate toll (₽1000) with no `route_to` warning.
   10. **Five Poké Balls missed** a half-HP Pidgey. That's unlikely, but may just be luck.

## Restart (seed 4242, new layout, frozen at 322bbd6)

Segment 1 found two logic gaps (Wise Trio's east door, and the Underground
switch room from the warehouse side), fixed in ef59c76 with the bridge
fixes in 322bbd6. Its stored layout is unbeatable under the fixed logic, so
the run restarts as a new game: seed 4242 now builds a different layout
(LOGIC_VERSION 2026-11-29.9, derived 4242, beatable, 0 strandings).
Restart checkpoints are named `j4242r-<nn>-<label>`; the `j4242-*` ones
belong to the old layout.
