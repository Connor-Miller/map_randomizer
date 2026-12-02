# Johto playthrough, seed 606 (needs learner, medium)

A frozen end-to-end run to check the v0.2.6 order guards (ADR 0020, 0022,
0023) in play, with FIELD MOVES set to NEEDS LEARNER (`hm_free` off): every
water crossing and HM use needs the HM's badge and a party Pokémon that
knows the move. MEDIUM difficulty (every enemy between the previous cap + 1
and the current cap; caps 9, 16, 20, 25, 30, 34, 37, 40; league 42–50).
Played alongside another run on another seed, port and save identity.

- **Scope** `johto` (goal Champion Lance, 13 battles in any order).
- **Seed** input 606, derived 2027809058 (attempt 5); 11 spheres, 48/48 key
  areas, 0 strandings, LOGIC_VERSION 2026-12-01.16.
  Spoiler: `luajit tools/seed.lua 606 --scope johto --needs-learner`.
  Spheres: Bugsy, Whitney, Pryce 1; Morty 3; Falkner, Jasmine 4; Chuck,
  league 5; Clair 9.
- **Options** (per launch): LEVEL SCALING on, LEVEL CAP on, FIELD MOVES
  needs learner (`hm_free` off), DIFFICULTY medium, NPC MARKERS on.
- **Launch** identity `crystal-run2`, port 8772, background.
- **Frozen at** 2122c7c (mod and tools; nothing edited but this log).
- **Rules** no `debug_teleport`, `debug_party`, `debug_give` or `debug_map`;
  no data or flag edits. Checkpoints are named `j606-<nn>-<label>`.

## Segment 1 (seed 606, new game, frozen at 2122c7c)

Launch confirmed seed 2027809058 (`layout_source: "save"`), `logic_version`
2026-12-01.16, `hm_free` false, cap on at 9; PERMAREPEL, RETURN_WING and
SUPER_RARE_CANDY in the bag.

1. **Result: 13/13, Champion Lance beaten** (`get_progress` complete). Never
   truly stuck. Last checkpoints **`j606-41-beat-clair-13of13`** (13/13) and,
   after the extra guard checks, `j606-43-tower-cleared-card-key`. Game
   stopped gracefully (`options_restored`); no `love` process left on 8772.
   Reloads: 4 (Bugsy try 1, Pryce try 1, Will try 1, the Victory Road rival);
   no deliberate blackouts.
2. **Order of the 13:** Whitney (PLAIN) → Bugsy (HIVE) → Pryce (GLACIER) →
   Morty (FOG) → Falkner (ZEPHYR) → Jasmine (MINERAL) → **Will → Koga →
   Bruno → Karen → Lance at 6 badges** → Chuck (STORM) → Clair (beaten;
   RISING not collected). Checkpoints: `-03-plainbadge`, `-06-hivebadge`,
   `-09-glacierbadge`, `-14-fogbadge`, `-18-zephyrbadge-egg-held`,
   `-21-mineralbadge`, `-26-beat-will`, `-27-beat-koga`, `-28-beat-bruno`,
   `-29-beat-karen`, `-30-champion`, `-33-stormbadge`, `-41-beat-clair-13of13`.
3. **Party at the end (all L47, the cap after the league at 7 badges):**
   - Machoke: ThunderPunch, Strength, Ice Punch, Karate Chop.
   - Feraligatr: Whirlpool, Icy Wind, Bite, Surf.
   - Magneton: Sonicboom, Thunder Wave, Lock-On, Tri Attack.
   - Graveler: Tackle, Defense Curl, Rock Throw, Magnitude.
   - Pidgeot: Wing Attack, Sand-Attack, Gust, Quick Attack.
   (Togepi hatched and sits in Box 1.)
4. **Calls ≈ 640:** battle ~300 (fight ~250, switch ~45, run ~5),
   travel ~125 (travel_to ~95, route_to ~25, walk_to ~5), dialogue/talk ~55,
   items and services ~75 (use_item ~45, heal ~15, buy ~10, level_to_cap 9,
   teach 6), checkpoints ~50, puzzles 10, swap_party ~25, flags/state/
   progress ~15, screenshots 4, shell ~15, launch/stop 2.
5. **Order guards checked in play (v0.2.6):**
   - **ELM_EGG after ZEPHYR (ADR 0022): fixed.** Falkner beaten with the
     Mystery Egg in the bag; Elm took it (ElmAfterTheftScript path), set
     EVENT_GAVE_MYSTERY_EGG_TO_ELM, and the aide's Poké Ball scene still
     played. Togepi egg from the Violet aide afterwards.
   - **Azalea well Rocket (ADR 0020): fixed.** Slowpoke Well cleared before
     Kurt was ever talked to (well reached through the Ruins of Alph); the
     Rocket flag was set after the well, and Kurt gave the Lure Ball.
   - **Dragon Shrine quiz waits for Clair (ADR 0023 #2): fixed.** Entered
     the shrine before Clair: no quiz. Entered again after Clair: the quiz
     started on entry.
   - **CARD KEY after the tower (ADR 0023 #1): fixed.** Radio Tower 5F was
     reachable from DRAGONS_DEN_1F, skipping the 3F shutter; beat the fake
     director and the boss without ever meeting the real director. On the
     next map entry CARD_KEY was in the bag with EVENT_RECEIVED_CARD_KEY and
     EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER set.
   - **Elm's aide reaching Violet (ADR 0023 #3): not exercised.** Falkner's
     assistant call arrived normally (nothing overwrote it), so the aide was
     in Violet by the cart's own call.
   - **Floria before Goldenrod (ADR 0023 #4): not exercised.** Goldenrod City
     was the third map of the run.
   - **RADIO_CARD during the takeover (#5): not exercised** (quiz done before
     the takeover, at 1 badge).
   - **Copycat (#6):** Kanto, out of johto scope.
6. **HM / badge / learner findings:** never asked to cross water or use an
   HM without its badge and a learner. Before FOG, Surf (known by Croconaw
   since the Dance Theater) was never planned on water; after FOG every
   surf hop had Feraligatr. Strength (Union Cave B1F, Cianwood Gym,
   Blackthorn Gym) only after PLAIN with Machoke knowing it. Whirlpool
   (Dragon's Den) only after GLACIER with Feraligatr knowing it. Cut was
   never needed (Clair's route opened after the hideout without it); Fly
   and Waterfall were never planned.

Running notes:

- Starter Totodile (`j606-01-starter`), candied 5→9 (Rage). Goldenrod first
  (Cherrygrove → warehouse → Mt. Mortar 1F outside → Goldenrod City), so
  the **Floria guard can't be checked on this save**: Goldenrod City came
  before Route 36. 10 Poké Balls + 3 Potions at Dept Store 2F. Machop L4
  (Mt. Mortar 1F outside), candied to 9.
- **Whitney (PLAIN)** 1st (`-02-whitney-gym`, `-03-plainbadge`), cap 9:
  Machop's Low Kick, first try. Badge from the (8,5) scene then a second
  talk. Cap 16.
- Bugsy try 1 (`-04-bugsy-gym`): Bug Catcher Benny's L10/12/15 Beedrills
  (Fury Attack) out-traded Totodile/Machop; reloaded. Pidgey L11 on Route 34
  and Geodude L10 in Union Cave 1F (`pace` 40 encounters on Mt. Mortar
  outside found none at 5%). RADIO CARD on the way (quiz: yes, yes, no,
  yes, no), before any takeover.
- **Bugsy (HIVE)** 2nd (`-05-bugsy-gym-team`, `-06-hivebadge`), cap 16:
  Geodude's Rock Throw swept (Butterfree, Beedrill, Scyther L16). Cap 20.
- Pryce try 1 (`-07-pryce-gym`): Dewgong's Aurora Beam/Headbutt crits; out
  of healing, reloaded, walked 15 hops for 5 Super Potions (₽3500).
- **Pryce (GLACIER)** 3rd (`-08-pryce-gym-potions`, `-09-glacierbadge`),
  cap 20: Seel L17, Dewgong L19 (Machop Karate Chop), Piloswine L20
  (Blizzard OHKO'd Machop; Croconaw's Water Gun + 2 Super Potions). Cap 25.
  TM16 Icy Wind to Croconaw.
- HM Surf (`-10-hm-surf`): Kimono Girls L21, taught to Croconaw (no FOG).
- Burned Tower rival (`-11-burned-rival`; no save before it, the scene
  fired on arrival) and the beasts.
- **Morty (FOG)** 4th (`-12-morty-gym`, `-13-morty`, `-14-fogbadge`), cap
  25: Graveler's Magnitude through Gastly/Haunter/Gengar/Haunter. Cap 30
  (Feraligatr, Machoke). Surf now usable (Feraligatr knows it + FOG).
- Mr. Pokémon via Cianwood → Route 41 surf → Olivine (`-15-mystery-egg`).
  Elm's "disaster" call rang on leaving.
- **Falkner (ZEPHYR)** 5th (`-16-falkner-gym`, `-17-falkner`,
  `-18-zephyrbadge-egg-held`), cap 30, **with the Mystery Egg still in the
  bag** (deliberate, for ADR 0022). Elm's assistant call rang right after
  ("My assistant is at the POKéMON CENTER in VIOLET CITY"), so
  EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER was cleared by the cart's own
  call, not the elms_aide guard (the call was never overwritten here).
  Cap 34. Missed Machoke's Vital Throw: my learn table omitted it.
- **Out of order, fixed: Elm took the egg after ZEPHYR** (`-19-elm-egg`).
  ELMS_LAB, egg in bag, ZEPHYR held: Elm's lines were "CHRIS, this is
  terrible… what was MR.POKéMON's big discovery?" → "CHRIS handed the
  MYSTERY EGG to PROF.ELM" (the ElmAfterTheftScript path, elmegg.lua
  skipping the badge check). EVENT_GAVE_MYSTERY_EGG_TO_ELM true; the aide's
  Poké Ball scene at (4,8) still played on the way out although
  EVENT_ELMS_AIDE_IN_LAB was set. No officer scene on entry.
  PERMAREPEL switched on after the Route 40/41 Tentacruel kept trapping.
- VIOLET_AIDE: Togepi egg from the aide at Violet PC (4,3).
- Cherrygrove rival (Bayleef L34 alone), no save possible before it.
- Lighthouse (sailors/gentlemen L31–33, Kingler's Vicegrip ~34/hit), Cianwood
  Pharmacy SecretPotion (reached through Radio Tower 4F), Amphy.
  Bought TM ThunderPunch + Ice Punch for Machoke, 12 Super Potions, 3
  Revives, 3 Full Heals.
- **Jasmine (MINERAL)** 6th (`-20-jasmine-gym`, `-21-mineralbadge`), cap
  34: Graveler's Magnitude on the Magnetons, Feraligatr's Surf on Steelix.
  Cap 37, Pidgeot.
- HM Strength (`-22-hm-strength`) from the Olivine Café, taught to Machoke
  (PLAIN held).
- **Out of order, fixed: Slowpoke Well cleared before talking to Kurt**
  (`-23-well-before-kurt`). The well was reachable through the Aerodactyl
  chamber puzzle → Inner Chamber → Whirl Island Cave → SLOWPOKE_WELL_B1F
  (17,15). Before: EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET false (Rocket
  standing), EVENT_KURTS_HOUSE_KURT_1 false. Four grunts L35–37; the last
  one's scene showed Kurt ("Way to go, CHRIS! TEAM ROCKET has taken off")
  and moved me to KURTS_HOUSE, party healed. After: CLEARED_SLOWPOKE_WELL
  and EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET both true (the well_rocket
  guard's write). Talking to Kurt then gave the Lure Ball.
- League at 6 badges (sphere 5): ELITE_FOUR reachable through Union Cave
  B1F Strength boulders (`solve_puzzle({3,11})`, 4 pushes, Machoke +
  PLAIN) → Mt. Mortar 1F inside → Ecruteak → Indigo PC. At k=6 the league
  scales to Will 36, Koga 38, Bruno 40, Karen 42, Lance 44 (ADR 0012
  amendment: the cap follows each member after Will).
  `-24-league-start`: bought 10 Hyper Potions, 3 Full Restores, 3 Revives.
- **Will try 1 lost** (team Feraligatr/Graveler/Machoke/Pidgeot all L37):
  Psychic did 55–82 a hit to every non-resisting Pokémon (Pidgeot 68,
  Graveler 90, Machoke OHKO). Blackout-equivalent; reloaded `-24`.
- Victory Road rival (on the way out to find a Psychic answer) also lost to
  Meganium's Razor Leaf crits; reloaded `-24` again and routed around
  VICTORY_ROAD with `avoid`.
- Mareep/Flaaffy, Murkrow and Girafarig have no wild source in this logic;
  Sneasel only at night. Route 38's Magnemite is level-scaled into
  **Magneton L35–37**: `pace({species:"MAGNEMITE"})` ran from four Magnetons
  before I noticed (friction). Caught Magneton L37 (Sonicboom, Thunder Wave,
  Lock-On, Tri Attack; no Electric attack). Togepi hatched on Route 41;
  deposited at Indigo. Union Cave B1F boulders reset after the reload
  (second `solve_puzzle`).
- **Will** (`-25-league-magneton`, `-26-beat-will`): Magneton's Thunder Wave
  on Xatu, Feraligatr's Bite, Pidgeot's Wing Attack on Exeggutor, Machoke's
  ThunderPunch on Slowbro (after it Cursed twice), Graveler/Pidgeot on the
  last Xatu. Super Candy then revived the two fainted Pokémon at L38.
- **Koga** (`-27-beat-koga`): Ariados' Giga Drain OHKO'd Graveler (4×);
  Magneton walled Muk completely (Sludge Bomb/Toxic don't affect Steel) and
  finished it with Sonicboom; Crobat paralysed then ThunderPunch.
- **Bruno** (`-28-beat-bruno`): Pidgeot's Wing Attack swept the
  Hitmons and Machamp, Feraligatr's Surf on Onix. **Missed Graveler's
  Earthquake** (L41) and later Machoke's Cross Chop: my learn tables
  didn't name them and `level_to_cap` declined (the known gap; my error).
- **Karen** (`-29-beat-karen`): Machoke vs Umbreon and Gengar (Gengar spent
  every turn on Dream Eater against an awake Machoke), Pidgeot vs
  Vileplume, Graveler vs Murkrow, Feraligatr vs Houndoom.
- **Lance** (`-30-champion`, Hall of Fame save): Thunder Wave + ThunderPunch
  on Gyarados, Graveler's Rock Throw on Charizard, Machoke Ice Punch and
  Feraligatr Icy Wind on three Dragonites (one Full Restore), Surf on
  Aerodactyl. 11/13; Chuck and Clair left.
- **Chuck (STORM)** 7th (`-31-chuck-gym`, `-32-chuck`, `-33-stormbadge`),
  after the league: Cianwood Gym boulders `solve_puzzle({4,2})` (3 trainer
  interruptions, 3 pushes, Machoke Strength + PLAIN); Pidgeot swept Primeape
  and Poliwrath. Cap now 47 (Lance's ace at 7 badges). The 7th badge started
  the takeover (EVENT_GOLDENROD_CITY_CIVILIANS set; Elm's "radio talking
  about TEAM ROCKET" call). Union Cave B1F boulders needed a third
  `solve_puzzle` on the way.
- LAKE_LANCE (`-34-lake-lance`): red Gyarados at (18,22) by `walk_to(18,23)`
  + A (talk_to over water not tried after run 202's note), then Lance.
- Rocket Hideout (entered from BLACKTHORN_CITY → MAHOGANY_MART_1F during the
  takeover): security-camera grunts fired 3 times before I read the secret
  switch at (19,11) from (19,12) by hand (TeamRocketBaseB1F.asm bg_event; no
  tool support). Passwords (`-35-passwords`): the RATICATE TAIL grunt
  wandered off his listed cell after the fight, so `talk_to(5,14)` said
  `nothing_there`; found him at (7,14) by screenshot. **Planner gap again:**
  `travel_to(HAIL_GIOVANNI)` took the west stairs to B3F (3,2) and stopped
  `no_path`; read the locked door from (10,10) facing up by hand, then the
  Murkrow (`-36-hail-giovanni`). B2F generator door read by hand from
  (14,13). Executives, three Electrodes (Graveler, two Explosions),
  **HM Whirlpool** (`-37-hm-whirlpool`), taught to Feraligatr (GLACIER held).
- After the hideout `route_to(CLAIR)` needed only Strength and the
  Blackthorn boulders (MAHOGANY_TOWN#3 → BLACKTHORN_GYM_1F); no Cut.
- **Out of order, fixed: Dragon Shrine entered before Clair.** DRAGON_SHRINE
  was reachable through GOLDENROD_CITY#9 → ILEX_FOREST_AZALEA_GATE#1 (18
  hops). Flags before: EVENT_BEAT_CLAIR false, ENGINE_RISINGBADGE false.
  Entered at (4,9), waited 180 frames, walked to (4,7): no quiz scene
  (DragonShrine.asm scene 0 would start it on entry). I didn't talk to the
  elder: his object script gives a Dratini when EVENT_GOT_DRATINI is unset
  (harmless, but not part of the check).
- **Clair** (`-39-clair-gym`, `-40-clair`, `-41-beat-clair-13of13`): Union
  Cave B1F boulders a fourth time, Dragon's Den with Whirlpool, Blackthorn
  Gym 2F `solve_puzzle()` (18 pushes, 4 trainer interruptions). Machoke's
  Ice Punch and Feraligatr's Icy Wind on the Dragonairs; Kingdra worn down
  by Thunder Wave + Tri Attack and finished by Pidgeot. **13/13.**
- After 13/13, guard checks only: fake director (`-42-fake-director`,
  six Koffing/Weezing, three Selfdestructs/Explosions), then the boss at
  (16,5) and the CARD KEY (`-43-tower-cleared-card-key`), then the shrine
  quiz started on entry after Clair. Stopped there.

## Bugs and friction, ranked

1. **Logic gap: RADIO_TOWER doesn't require FAKE_DIRECTOR.**
   `catalog.lua:473` gives RADIO_TOWER (RADIO_TOWER_5F 16,5) `req = {
   "TAKEOVER", "STARTER" }`. The boss is a coord event
   (`RadioTower5F.asm:430`, `coord_event 16, 5,
   SCENE_RADIOTOWER5F_ROCKET_BOSS`), and only FakeDirectorScript
   (`RadioTower5F.asm:48`, `setscene SCENE_RADIOTOWER5F_ROCKET_BOSS`) arms
   that scene. Reproduced at `j606-41-beat-clair-13of13`: `travel_to
   (RADIO_TOWER)` reached (16,5) through DRAGONS_DEN_1F#2 and stopped
   "arrived" with nothing happening (CLEARED_RADIO_TOWER false). It worked
   only after FAKE_DIRECTOR at (0,3), which this seed could reach (Dept Store
   3F#2 → 5F west). A layout where 5F east is reachable but (0,3) isn't
   would make CLEARED_RADIO_TOWER, CLEAR_BELL and the card_key guard
   unreachable while the logic counts them. Not blocking here (johto goal
   met first). Fix idea: RADIO_TOWER `req` += `BASEMENT_KEY` (the fake
   director's grant).
2. **`level_to_cap` silently drops moves outside the learn table** (known
   gap). Cost Machoke Vital Throw and Cross Chop and Graveler Earthquake;
   I learned of each only from the returned text. A dry run listing the
   moves each Pokémon would be offered would prevent it.
3. **Rocket Hideout still needs three hand-read bg_events** (known): the B1F
   secret switch (19,11) from (19,12), the B3F boss door (10,9) from (10,10)
   (`travel_to(HAIL_GIOVANNI)` → west stairs → `no_path`), and the B2F
   generator door (14,12) from (14,13). Three camera ambushes before the
   switch.
4. **`pace({species})` doesn't match level-scaled evolutions.** On Route 38
   `route_to({catch:"MAGNEMITE"})` showed Magnemite L16, but every encounter
   was a scaled Magneton L35–37; `pace({species:"MAGNEMITE"})` ran from four
   of them. Same for Geodude/Graveler. Match the family, or report the
   scaled species in `catch`.
5. **`talk_to` on a wandering trainer's listed cell:** the RATICATE TAIL
   grunt moved after the battle, `talk_to(5,14)` → `nothing_there`; he was
   at (7,14). `trainers_left`/`talk_to` could track the object's live cell.
6. **Union Cave B1F boulders reset on every reload/revisit** and the planner
   routes through them often (4 `solve_puzzle` calls this run).
7. **Battle tooling:** `enemy_switched` stops on every send-out (~40 extra
   calls); with a named move and `repeat`, the tool kept using Wing Attack
   on Bruno's Onix (resisted) until the HP guard tripped.
8. **Medium difficulty is steep with a starter + early catches.** Will at 6
   badges (L35–37 Psychics) did 55–90 a hit to non-resisting L37s and won
   the first try; the wild level-scaling makes late catches arrive at the
   cap (good), but several species have no wild source in this logic
   (Mareep, Murkrow, Girafarig), so Psychic answers were thin.
9. **Cosmetic:** the Olivine rival scene ("the GYM LEADER isn't here,
   she's at the LIGHTHOUSE") played after Jasmine was already beaten.
