# Johto playthrough, seed 202 (needs-learner run)

A run to prove a seed the mod accepts can be finished with FIELD MOVES set
to NEEDS LEARNER (`hm_free` off): every water crossing and HM use needs the
HM's badge and a party Pokémon that knows the move. Played alongside two
other runs on other seeds, ports and save identities.

- **Scope** `johto` (goal Champion Lance, 13 battles in any order).
- **Seed** input 202, derived 202 (attempt 1); 13 spheres, 48/48 key
  areas, 0 strandings, LOGIC_VERSION 2026-11-30.13.
  Spoiler: `luajit tools/seed.lua 202 --scope johto --needs-learner --doors`
  (the same layout as without `--needs-learner`).
- **Options** (per launch): LEVEL SCALING on, LEVEL CAP on, NPC MARKERS on,
  FIELD MOVES needs learner (`hm_free` off), difficulty easy. PERMAREPEL,
  RETURN WING and SUPER CANDY in the bag at launch.
- **Launch** identity `crystal-run2`, port 8772, background.
- **Frozen at** 96b7914; a blocking bug ends the run instead of being
  patched.
- **Rules** no `debug_teleport`, `debug_party`, `debug_map`, `debug_give`;
  no data, flag or option edits. Checkpoints are `j202-<nn>-<label>`.

## Segment 1 (frozen at 96b7914)

1. **Result: 13/13, Champion Lance beaten** (`get_progress` complete), but
   only after a reload: the first line of play was **truly stuck at 5
   badges** by an order-dependent story event the logic doesn't model
   (bug 1). Launch confirmed seed 202 (`layout_source: "save"`),
   `logic_version` 2026-11-30.13, `hm_free` false, cap on at 9;
   PERMAREPEL, RETURN WING and SUPER_RARE_CANDY in the bag. Last checkpoint
   **`j202-46-b-champion`** (the Hall of Fame save). Game stopped
   gracefully (`options_restored`); no `love` process left.
2. **Badges in order (final line):** Pryce (GLACIER) → Falkner (ZEPHYR) →
   Bugsy (HIVE) → Morty (FOG) → Whitney (PLAIN) → Jasmine (MINERAL) →
   Chuck (STORM) → Clair (beaten; RISING not collected) → Will → Koga →
   Bruno → Karen → Lance. Reloads: one at Clair (`-38`), plus the line
   restart from `-04-hm-surf` for bug 1. No blackouts.
3. **Party at the end (all L50, the cap):**
   - Feraligatr: Bite, Surf, Cut, Icy Wind.
   - Magneton: Tackle, Thundershock, Supersonic, Sonicboom.
   - Togetic: Shadow Ball, Charm, Metronome, Sweet Kiss.
   - Poliwhirl: Whirlpool, Hypnosis, Water Gun, Strength.

   No Ethers: Feraligatr finished Karen with its last Surf PP, and Lance
   needed Hypnosis + a Revive for Icy Wind.
4. **Calls ≈ 650** (≈215 on the stuck line, ≈435 after the reload):
   - battle ~260, travel ~130 (travel_to ~95, route_to ~30, walk_to ~10)
   - dialogue/talk ~70, items and services ~85 (use_item ~40, heal 20,
     return_home 16, level_to_cap 15, buy 10, teach 8)
   - checkpoints ~50, puzzles 8, state/flags/progress ~20, shell ~22
     (spoiler, pokecrystal scripts, log), screenshots 3, launch/stop 2
5. **HM / badge / learner findings** (the question this run was for):
   - **Never asked to cross water or use an HM without its badge and a
     learner.** Every water hop came after FOG with Feraligatr knowing Surf
     (Lake of Rage via Routes 40/41, Slowpoke Well, Dragon's Den side). The
     only Whirlpool hops (Route 41 to the Olivine Cafe) came after GLACIER
     with Poliwhirl knowing it. Strength boulders came after PLAIN, with
     Poliwhirl. Cut was planned only after HIVE with Feraligatr knowing Cut.
   - Before FOG, `route_to` always listed `SURF` as missing with "needs the
     FOG badge" (`help`) even though Totodile knew Surf from the Dance
     Theater on: correct.
   - `help` names learners correctly ("teach HM_STRENGTH to FERALIGATR or
     POLIWHIRL"). `route_to({learner:"WATERFALL"})` gave usable sources,
     including Violet City surfing Poliwag (2% rate, 1–2 encounters).
   - Fly was never planned or needed. Waterfall was never used in the
     field: RISING (22 hops) was skipped as not needed for 13/13.
   - The one true block was not an HM or badge issue (bug 1).

Running notes (badges in order, checkpoints):

- Starter Totodile (`j202-01-starter`), candied to 9. Mr. Pokémon, 10 Poké
  Balls at Dept Store 2F. Caught Magnemite on Route 39 (2% encounter rate,
  6 encounters), candied to 9.
- **Pryce (GLACIER)** 1st (`-02-pryce-gym`, `-03-glacierbadge`), first try:
  Magnemite's Thundershock for Seel and Dewgong; Piloswine L9 (Blizzard,
  Icy Wind, Hyper Potion) was beaten by Totodile's Rage with 3 Potions.
  TM16 Icy Wind to Totodile. Cap 16.
- HM Surf from the Dance Theater (Kimono Girls at L7, Sonicboom), taught to
  Totodile (`-04-hm-surf`). No FOG badge, so it isn't usable on water.
- **Falkner (ZEPHYR)** 2nd (`-05-falkner-gym`, `-06-zephyrbadge`): Violet Gym
  sits behind Azalea Town #1, reached through the one-way Mt. Mortar 1F
  exit mat. `dead_end.stuck` true in VIOLET_GYM ("no way back on foot"),
  although `route_to(nearest POKECENTER)` found a 12-hop walk (Route 46
  drop, Ice Path, Goldenrod City → Violet PC) with `no_return`. Left by
  `return_home` (RETURN WING, hinted by `route_to(BUGSY)`). Cap 20,
  Croconaw.
- **Bugsy (HIVE)** 3rd (`-07-bugsy-gym`, `-08-hivebadge`): Magnemite swept.
  Cap 25; Croconaw learned Bite.
- RETURN WING back to Goldenrod; Burned Tower rival by a 28-hop walk
  (Route 43 toll ₽1000 paid) (`-09-burned-rival`, forced save mid-scene),
  beasts (`-10-beasts`).
- **Morty (FOG)** 4th (`-11-morty-gym`, `-12-fogbadge`), first try:
  Croconaw's Bite. Cap 30: Feraligatr, Magneton. Surf now usable.
- **Elm's egg lost:** having beaten Falkner before visiting Elm with the
  Mystery Egg, Elm's script (`ElmCheckGotEggAgain`: ZEPHYRBADGE is checked
  before `EVENT_GAVE_MYSTERY_EGG_TO_ELM`) only says "Didn't you meet my
  assistant?". `travel_to(ELM_EGG)` arrived and talked, but GAVE_EGG / BALLS
  can never be set now. The logic's ELM_EGG only needs MYSTERY_EGG.
  GAVE_EGG gates Route 30's battle demo (catalog.lua:281) and Cherrygrove
  Mart; if the seed ever needs that corridor, this order strands the run.
  (Not blocking so far.)
- VIOLET_AIDE: Togepi egg, ROUTE32_OPEN.
- **Whitney (PLAIN)** 5th (`-13-whitney-gym`, `-14-plainbadge`), first try,
  Feraligatr's Surf through 2 Stomp flinches (9 HP left). Badge needed
  leaving and re-entering. Cap 34.
- Poliwag (Waterfall learner, `route_to({learner:"WATERFALL"})`: Violet
  City water, 2% rate, 1 encounter) caught surfing in Violet City, candied
  to Poliwhirl L34 (`-15-poliwhirl`). A roaming Entei L40 on Route 32 on the
  way (ran).
- **Truly stuck (`j202-17-stuck-no-gave-egg`, ROUTE_30 (5,27), 5 badges
  GLACIER ZEPHYR HIVE FOG PLAIN; HM_SURF only; party Feraligatr (Bite, Surf,
  Rage, Icy Wind), Magneton, Poliwhirl, Togepi egg).** Everything left goes
  through Route 30 → Route 31. `route_to(JASMINE_LIGHTHOUSE)` / `HIDEOUT` /
  `ROCKET_PASSWORDS` / `ROUTE_31` all say `missing: ["CUT"]` at the Route 30
  hop; with `assume: ["GAVE_EGG"]` the Lighthouse plan is fine (the battle
  demo corridor (5,24)-(5,26)). In game the demo Youngster at (5,26) blocks
  the walk (`walk_to(4,0)` `no_path`, `blocked_by_npc` YOUNGSTER; talking
  gives "This is a big battle! Leave me alone!"). The loop: CUT = ILEX_CUT ←
  CLEARED_SLOWPOKE_WELL ← STRENGTH ← HM_STRENGTH (Olivine Cafe via Route 41)
  ← WHIRLPOOL ← HIDEOUT ← Route 31 ← CUT or GAVE_EGG. HM_WATERFALL is
  reachable but useless without RISING (Clair ← Blackthorn boulders ←
  STRENGTH). So the save can't be finished: the stored layout is beatable
  only if the egg reaches Elm before ZEPHYR, which the logic doesn't know.
  Nothing here was water or a missing badge/learner: Surf was always held
  with its FOG badge when a plan used water.

## Segment 1b: replay from `j202-04-hm-surf` with the egg delivered first

Same save identity and launch. Loaded `j202-04-hm-surf` (GLACIER only),
travelled to ELM_EGG first: the officer scene (rival naming screen: START,
A) then Elm took the Mystery Egg (EVENT_GAVE_MYSTERY_EGG_TO_ELM), and the aide
gave 1 Poké Ball on leaving. Then the same order as before:

- **Falkner (ZEPHYR)** (`-18-b-zephyrbadge`): Magnemite missed twice under
  Mud-Slap and fainted this time; Totodile's Icy Wind won.
- **Bugsy (HIVE)** (`-19-b-hivebadge`), rival + beasts, **Morty (FOG)**
  (`-20-b-morty-gym`, `-21-b-fogbadge`), Violet aide, **Whitney (PLAIN)**
  (`-22-b-whitney-gym`, `-23-b-plainbadge`). Whitney's badge came from the
  scene at (8,5) as you step away ("Oh, no. You made WHITNEY cry."), then
  talking again; you don't need to leave the gym.
- Poliwag again in Violet City (`-24-b-poliwhirl`).
- `route_to(JASMINE_LIGHTHOUSE)` now plans through Route 30 (`uses GAVE_EGG`).
- Lighthouse (Jasmine explained), SecretPotion from Cianwood Pharmacy (behind
  ROUTE_36 #3), Amphy (`-25-b-amphy`). Togepi hatched on the way.
- **Jasmine (MINERAL)** 6th (`-26-b-jasmine-gym`, `-27-b-mineralbadge`):
  Feraligatr's Surf, 3 turns. Cap 37.
- Lake of Rage via Routes 40/41 **surfing** (Feraligatr + FOG): red Gyarados
  (`-28-b-lake-of-rage`); `talk_to(18,22)` said `no_path` (it doesn't plan
  over water) while `walk_to(18,23)` surfed there. HELP_LANCE.
- Rocket Hideout: B1F security-camera grunts fired 5 times as `trainer`
  interruptions (5 × 2 battles), Lance's heal on B2F, passwords
  (`-29-b-passwords`; each grunt needs a second talk after the battle to say
  it). **Planner gap:** `travel_to(HAIL_GIOVANNI)` went down the west stairs
  to B3F (3,2) and stopped `no_path`, because the boss room opens only after
  reading the locked door at (10,9)/(11,9) from (10,10) (bg_event
  `TeamRocketBaseB3FLockedDoor`) — the walker never reads it. Same on B2F:
  the generator door (14,12) had to be read by hand from (14,13)
  (`-30-b-generator-door`). Murkrow gives HAIL GIOVANNI. Executives, 3
  Electrodes; HM Whirlpool from Lance (`-31-b-hm-whirlpool`), taught to
  Poliwhirl.
- HM Strength from the Olivine Cafe via Route 41 **whirlpools** (Poliwhirl +
  GLACIER) (`-32-b-hm-strength`), taught to Poliwhirl. One `timeout` on the
  long Route 41 surf; a retry finished.
- Slowpoke Well B1F (entered from Blackthorn #7) cleared (`-33-b-slowpoke-well`);
  its boulders: `solve_puzzle({17,15})`, 3 pushes, one call.
- HM Cut in Ilex Forest (`-34-b-hm-cut`): no tool herds the Farfetch'd and no
  marker shows it; I read IlexForest.asm and herded it by hand (talk at
  (14,31); from (15,24) facing down; from (15,28) facing down; from (11,35)
  facing left), ~14 calls. Cut taught to Feraligatr (HIVE held).
- **Chuck (STORM)** 7th (`-35-b-chuck-gym`, `-36-b-stormbadge`): Cianwood
  Gym boulders by `solve_puzzle({4,2})` (4 calls with 3 trainer
  interruptions); Magneton's Thundershock (crit) on Poliwrath. Cap 40,
  Togetic. The Route 43 Gate toll was charged a second time on the way.
- **Clair** 8th (`-37-b-clair-gym`, `-38-b-clair-boulders`, `-39-b-clair-ready`,
  `-40-b-beat-clair`): Blackthorn 2F boulders `solve_puzzle()` (3 calls,
  18 pushes). First try lost Poliwhirl to Kingdra (Full Heal, Hyper Potion,
  Hyper Beam); reloaded, won with Icy Wind/Bite on the Dragonairs and
  Poliwhirl's Hypnosis + Strength on Kingdra. Cap 42. RISING skipped (22
  hops, not needed for 13/13), so Waterfall was never used in the field.
- To the league: Slowpoke Well boulders had reset again (third
  `solve_puzzle` there; `travel_to` stops with `manual_step` every visit),
  Victory Road rival won, Indigo PC (`-41-b-league-start`), 10 Hyper
  Potions and 5 Full Restores bought.

- **Will, Koga, Bruno, Karen, Lance** (`-41-b-league-start` …
  `-45-b-beat-karen`, `-46-b-champion`), all first try, healing between
  rooms with Hyper Potions, Super Potions, Full Restores and the Super
  Candy (each use also revived a fainted Pokémon with its level-up HP).
  League levels: Will 41–42, Koga 41–44, Bruno 42–46, Karen 43–48, Lance
  46–50, against a cap of 42→44→46→48→50.

## Bugs and friction, ranked

1. **Blocker, logic: ELM_EGG is lost after ZEPHYR, and the seed needed it.**
   - `catalog.lua:410` gives ELM_EGG `req = "MYSTERY_EGG"` only, so spheres
     allow Falkner (sphere 1) before ELM_EGG (sphere 2).
   - In the game, `ElmsLab.asm` `ElmCheckGotEggAgain` checks ENGINE_ZEPHYRBADGE
     ("Didn't you meet my assistant?") before EVENT_GAVE_MYSTERY_EGG_TO_ELM, so
     once you hold ZEPHYR the egg can never be handed in.
   - GAVE_EGG opens Route 30's battle demo corridor (`catalog.lua:281`), the
     sphere-3 way to Route 31. Without it, Lighthouse / Hideout / passwords
     all show `missing: ["CUT"]`, and CUT ← Slowpoke Well ← STRENGTH ←
     WHIRLPOOL ← Hideout ← Route 31 is a loop. Truly stuck at
     `j202-17-stuck-no-gave-egg` (ROUTE_30 (5,27)). `route_to` never warned;
     `travel_to(ELM_EGG)` "arrived" and the talk silently did nothing.
   - Fix idea: ELM_EGG needs NOT ZEPHYR (or treat ZEPHYR as consuming it),
     and check the strand proof with that ordering.
2. **Rocket Hideout password doors aren't opened by the walker.**
   `travel_to(HAIL_GIOVANNI)` took the west stairs to B3F (3,2) and returned
   `no_path` next to a wall; the boss room opens only by reading the locked
   door (bg_event (10,9)/(11,9), from (10,10) facing up) with both
   passwords. The B2F generator door (14,12) is the same. The logic treats
   ROCKET_PASSWORDS / HAIL_GIOVANNI as opening the edge; the tools should
   read the door (like `hidden_item`) or report `manual_step` with
   `how: "face (10,9) and press A"`.
3. **Ilex Forest Farfetch'd herding has no tool support.** No marker, and no
   `solve_puzzle` mode. I herded it by reading IlexForest.asm: talk at
   (14,31), then from (15,24) facing down, (15,28) facing down, (11,35)
   facing left. ~14 calls.
4. **Slowpoke Well B1F boulders reset on every visit**, and the planner
   routes through the well a lot (Goldenrod → Blackthorn, Indigo). Each
   visit is `manual_step` → `solve_puzzle({17,15})` (3 times this run).
   Prefer other routes, or solve it inside `travel_to`.
5. **`talk_to` doesn't plan over water.** The red Gyarados at Lake of Rage
   (18,22) gave `no_path` while `walk_to(18,23)` surfed there.
6. **Battle tooling:**
   - a named `move` stops with `enemy_switched` on every send-out, even the
     same species (5 Gastly in a row): ~25 extra calls this run;
   - `lethal_risk` keeps citing a move with 0 PP (Pryce's Blizzard) and
     stops each turn;
   - `hp_below_next` stops very early with small chip damage.
7. **Route 43 Gate toll charged twice on one line** (₽1000 each, ~40 hops
   apart), both times through ROUTE_42 → ROUTE_43_GATE#1 heading to the
   warehouse.
8. **`route_to` note hop counts off:** "from where the route is 30 hops"
   (RETURN_WING hint) was 17 when planned from the Center.
9. **`level_to_cap` default `learn: "no"`** silently dropped Water Gun for
   Totodile; easy to miss when you meant to accept a move.
10. **`travel_to` `blocked` by wandering NPCs** in Goldenrod Dept Store 2F/6F
    (twice); a retry worked.
11. **dead_end.stuck** was true in VIOLET_GYM (Azalea pocket after Mt. Mortar
    1F's one-way mat) although `route_to(nearest POKECENTER)` found a
    12-hop walk out. I left by RETURN WING (`return_home`, hinted by
    `route_to`). The RETURN WING was used ~16 times and was the run's
    biggest time saver.
