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

## Restart segment 1 (seed 4242, frozen at 7919f7e)

1. **Result: 5 badges, then truly blocked.** `get_progress` 5/13. Launch confirmed seed 4242, `logic_version` 2026-11-29.9, `level_cap_on` true, cap 9, SUPER_RARE_CANDY in bag. (HEAD moved to 3275ab4 mid-run: smoke test and README only, no runtime change.)
   - Starter Chikorita (`j4242r-01-starter`), candied to L9 (Razor Leaf).
   - **Pryce** (`-03`, `-04-glacierbadge`): Razor Leaf sweep. Then a deliberate `black_out` out of the pocket.
   - **Falkner** (`-05`, `-07`, `-08-zephyrbadge`): lost once (a crit Gust on a Bayleef solo) and kept the whiteout. Caught Machop and Geodude in Mortar; Geodude's Rock Throw won.
   - **Whitney** (`-09`, `-10-plainbadge`): won on the 5th try (4 reloads). What worked: Reflect + PoisonPowder on Miltank, then Machop, then Geodude.
   - **Chuck** (`-11`, `-12-stormbadge`); then the rival in Victory Road (won, no checkpoint first: the scene started mid-travel).
   - **Jasmine** (`-13-secretpotion`, `-14`, `-15-mineralbadge`): Machoke's Karate Chop.
   - HM Strength, HM Surf (nobody can learn it) and SecretPotion collected.
2. **Party at the end:** Bayleef L31 (Synthesis, PoisonPowder, Razor Leaf, Reflect, fainted), Machoke L31 (Strength, Attract, Dynamicpunch, Karate Chop; 55/96, PAR), Graveler L31 (Selfdestruct, Harden, Rock Throw, Magnitude). All at the cap of 31.
   - `-16-blocked-blackthorn-1f` is softlocked. **Resume from `j4242r-15-mineralbadge`** and push the Blackthorn 2F boulders before stepping on 2F (8,7).
   - The game was stopped gracefully; no `love` process left.
3. **Calls ≈ 300:** battle ~116, travel 61, state 39, services 26 (incl. 4 `black_out`), dialogue 21, checkpoints 20, puzzles 6, shell 7, launch/stop 2, ToolSearch 1.
4. **Observations**
   - **Level cap:** 9→16→20→25→30→31. It never made a battle unwinnable. Whitney's Miltank at the cap took 5 tries.
   - **Super Candy:** 8 uses, every time a single call. `learn` slot replacement worked; Bayleef, Graveler and Machoke evolutions played. One `learn` value applies to every prompt (Machop was forced to trade Low Kick for Foresight).
   - **Markers:** right on every spot-check. Falkner and Chuck showed `trainer`. **Whitney kept `story` after the battle until PLAINBADGE/TM45** (the Segment 1 miss is fixed). Strength guy `story`. Cyndaquil's ball showed `story ELM_EGG`, not `gift`.
   - **New tools:**
     - `hint: blackout_only` and `black_out` (1 call each, ×3) are big wins. `respawn` is now correct.
     - `switch_offer`/`shift` works, and `fight` answers it "no" when you name a move.
     - The toll warning and `tolls_paid` work (₽824 taken).
     - Type-aware default move works for simple cases.
5. **Bugs and friction, ranked**
   1. **Blocker, logic/planner:** `route_to({key_area:"CLAIR"})` reports `BLACKTHORN_BOULDER_1/3` as `held:true` while `EVENT_BOULDER_IN_BLACKTHORN_GYM_1..3` are false. `travel_to` then took the one-way BLACKTHORN_GYM_2F#4 (8,7) into a 1F pocket (plus Dance Theater). That pocket has no wild cells and no reachable trainer. `route_to` says `hint: blackout_only` but `black_out()` gives `no_wild_here`. `route_to({trainers_left})` listed Lola (9,2) at hops 0; `talk_to(9,2)` gives `no_path`. Softlock.
   2. **`fight` default move:**
      - chose SELFDESTRUCT against a Teleport-only Abra (Graveler fainted itself);
      - chose STRENGTH into Gastly ("doesn't affect") for 5 repeat turns;
      - kept choosing a DISABLEd Tackle (`chose.refused`, 30 empty turns);
      - in repeat mode, a named status move with 0 PP silently fell back to Dynamicpunch and won a battle I was trying to lose;
      - ignores accuracy (Dynamicpunch first) and undervalues Magnitude.
   3. **Cianwood Gym:** `travel_to`'s `manual.how` says `solve_puzzle({x=4,y=1})`, which is Chuck's own cell. It returns "no push sequence found… come in by another entrance". `solve_puzzle({x:4,y:2})` solved it in 3 pushes.
   4. **`heal({go:true})`** from Mortar 1F (3,17) dropped a one-way ledge into the Cianwood PC pocket. The only warning was "does not move your whiteout respawn". It cost a blackout.
   5. **RNG:** `checkpoint_load` replays an identical RNG stream (same damage on the same inputs), so a retry only changes if you vary inputs. Miltank's Stomp flinched about 11 of 16 times when it moved first, with 5 crits in about 22. Worth a headless check of the flinch and crit rolls.
   6. Thunder Wave "didn't affect" Machoke and Bayleef once each (engine oddity).
   7. `buy` without x,y picks the Dept Store 2F clerk that sells no balls, and doesn't name the other clerk.
   8. `until: hp_below:12` still acted with Machoke already at 11.
   9. Mom's "save money?" call stops `travel_to` as `interrupted`.

## Second restart (seed 4242, frozen at the commit below)

Restart segment 1 softlocked in Blackthorn Gym 1F (a pocket the strand
proof accepted by circular reasoning; fixed in the commit before this
note, LOGIC_VERSION 2026-11-29.10, with the bridge fixes in 0cd96ff).
The `j4242r-*` layout is still beatable but has five one-way traps the
fixed logic would never ship, so the run restarts as a new game on a
layout the current logic produces: johto seed 4242 now derives 2014472934
(attempt 149, beatable, 0 strandings). Checkpoints are `j4242s-<nn>-<label>`.

## Second restart, segment 1 (seed 4242 → 2014472934, frozen at bc93a47)

1. **Result: 6 badges (Clair beaten, so `get_progress` is 6/13), stopped at about 350 calls.** At launch: seed 2014472934, `logic_version` 2026-11-29.10, cap on at 9, SUPER_RARE_CANDY in the bag.
   - **Starter:** Totodile (`j4242s-01-starter`).
   - **Falkner** (`-02`, `-03-zephyrbadge`): Totodile alone, won on 4 HP.
   - **Whitney** (`-04`, `-05-plainbadge`): Geodude's Magnitude, first try. The badge needed leaving the gym and coming back.
   - **Chuck** (`-06`, `-07`, `-08-stormbadge`): Croconaw's Strength. Before that: HM Strength, ₽1000 toll.
   - **Clair** (`-09`…`-12-beat-clair`): won on the 3rd try (2 reloads). Kingdra at the cap with a Full Heal, a Hyper Potion and Hyper Beam. What worked: draw out both items with Sleep Powder + Tackle, then hit it while asleep. RISINGBADGE from the shrine quiz (`-14-risingbadge`).
   - **Then:** Burned Tower rival, Beasts (`-15`).
   - **Morty** (`-16`…`-18-fogbadge`): Bite, then Magnitude.
   - **HM Surf** from the 5 Kimono Girls (`-19`).
   - **Bugsy** (`-20`, `-21`, `-22-hivebadge`): Surf.
   - **5 deliberate blackouts:** 4 to leave pockets, 1 to heal after Clair.
2. **Party at the end:** all at the cap of 35.
   - Feraligatr L35: Bite, Surf, Strength, Water Gun.
   - Graveler L35: Dynamicpunch, Defense Curl, Rock Throw, Magnitude.
   - Jumpluff L35: Sleep Powder, Synthesis, Stun Spore, Tackle.

   **Resume from `j4242s-22-hivebadge`** (Indigo Plateau PC, which is also the respawn).
   - Pryce needs CLEARED_SLOWPOKE_WELL.
   - Jasmine is sphere 7.
   - The Elite Four is reachable.
   - Game stopped gracefully; no `love` process left.
3. **Calls ≈ 350:** battle ~128, travel ~101 (route_to 35), dialogue ~37, services ~28 (heal 10, level_to_cap 8, black_out 6, teach 3, buy 1), checkpoints 25, puzzles 13, state 10, shell 7, launch/stop 2. Grind 0: it stops with `at_cap` at once.
4. **Observations**
   - **Level cap:** 9→16→20→25→30→31→35. The cap rises as soon as the leader is beaten (Whitney, Clair), before the badge. It never made a battle unwinnable. Clair's Kingdra at the cap was the hardest fight so far.
   - **Super Candy:** 8 uses, one call each. `{MOVE: slot}` answered several prompts in a row (Hoppip: PoisonPowder→Stun Spore→Sleep Powder). It evolved Croconaw, Feraligatr, Graveler, Skiploom and Jumpluff, but `text` never mentions the evolutions.
   - **Markers:** right on every spot-check.
     - Elm: gifts on Totodile and Chikorita; Cyndaquil's ball still says `story ELM_EGG`.
     - Falkner's gym was cleared after the win, and Whitney stayed `story` until her badge.
     - An item marker for TM Endure in Burned Tower B1F can't be reached (`talk_to` `no_path`).
   - **New tools:**
     - `black_out`: 1 call each time.
     - `buy` worked (`clerks_tried`).
     - The type-aware default picked Bite into Ghosts and Surf/Water Gun into Rock.
     - Cianwood's `manual.how` is now right: (4,2).
     - `until` is pre-checked as documented.
     - **A one-way warn did fail to show before a pocket** (bug 2).
5. **Bugs and friction, ranked**
   1. **`heal({go:true})` from BLACKTHORN_GYM_2F (6,7)** went 8 hops through Victory Road's one-way drop to ROUTE_32_POKECENTER_1F. From there `travel_to({key_area:"CLAIR"})` says `no_route` (missing SURF, WHIRLPOOL). It cost a blackout. The skip for heal points you can't come back from didn't fire.
   2. **Pending Ice Path boulders count as passable without STRENGTH.**
      - `travel_to({key_area:"HM_STRENGTH"})` went TIN_TOWER_8F→5F→ICE_PATH_B1F with **no one-way `warn`**, then stopped with `manual_step` ICE_PATH_BOULDER_1, in a pocket. Blackout.
      - `route_to({key_area:"WHITNEY"})` defaulted to that route too.
      - `trainers_left` lists those trainers as `manual_step`, not missing STRENGTH.
   3. **`travel_to({key_area:"CLAIR"})` from MAHOGANY_POKECENTER_1F** stopped at once with `manual_step` BLACKTHORN_BOULDER_3. That puzzle sits beyond the Mortar drop you must take to reach it. `travel_to({map:"BLACKTHORN_GYM_1F"})` worked.
   4. **The Indigo PC script hop** gives `manual_step` exit (14,1): `talk_to(14,1)` → `nothing_there`. The teleport guy is at (1,9).
   5. **`checkpoint_load` + identical inputs** (a batch of calls) replayed a different RNG: Dratini paralysed on turn 1. The earlier "identical stream" note doesn't always hold.
   6. **`black_out` on TIN_TOWER_5F** returned `reason:"gave_up"`, which isn't documented. A second call finished it.
   7. **`solve_puzzle` has no `on_encounter:"run"`:** Ice Path B1F took 6 calls with 5 wild interruptions.
   8. **No wild-finding aid at the cap:** `grind` returns `at_cap`, so catching meant walking blind with screenshots.
   9. **`warn` noise:**
      - drop lists repeated on every `travel_to`;
      - "already cut off" in PLAYERS_HOUSE_1F before the starter;
      - a toll `warn` on the Route 43 gate going north when none was charged.
   10. **`fight({shift:true})` at a `switch_offer`** returns `acted:false`, so `shift:false` is needed to decline. `level_to_cap` text repeats the "Delete an older move" lines.
