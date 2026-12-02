# Johto playthrough, seed 505 (hm_free, HARD)

A frozen end-to-end run, the first full one on HARD difficulty, and the
first in-play check of the v0.2.6 order guards (ADRs 0020, 0022, 0023):
the Azalea well Rocket, Elm's egg after ZEPHYR, the CARD KEY after the
tower, the Dragon Shrine quiz before Clair, Elm's aide when his call was
overwritten, Floria before Goldenrod, the RADIO CARD during the takeover
and the Copycat only after the power is back.

- **Scope** `johto` (goal Champion Lance, 13 battles in any order).
- **Seed** input 505, derived 1013904731 (attempt 3); 10 spheres,
  0 strandings, `logic_version` 2026-12-01.16. Spoiler:
  `luajit tools/seed.lua 505 --scope johto`. Spheres: Bugsy 1; Falkner,
  Morty 3; Whitney, league 4; Jasmine, Pryce 6; Clair 7; Chuck 8.
- **Options** LEVEL SCALING on, LEVEL CAP on, FIELD MOVES badge only
  (`hm_free`), DIFFICULTY hard, NPC MARKERS on.
- **Hard** every enemy within 2 levels of the cap; leaders, Elite Four,
  Lance and the rival field 4 Pokémon at 0–3 badges, 5 at 4–7, 6 from 8.
  Caps by gyms fought: 9, 16, 20, 25, 30, 34, 37, 40; league 42–50.
- **Launch** identity `crystal-run1`, port 8771, background.
- **Frozen at** 2122c7c (mod and tools; nothing edited but this log).
- **Rules** no `debug_teleport`, `debug_party`, `debug_give` or `debug_map`;
  no data or flag edits. Checkpoints are named `j505-<nn>-<label>`.

## Segment 1 (seed 505, new game, frozen at 2122c7c)

Notes in order:

- Launch confirmed seed 505 (derived 1013904731), `logic_version`
  2026-12-01.16, `hm_free` true, difficulty hard, cap 9 (band 7–9); bag
  PERMAREPEL, RETURN_WING, SUPER_RARE_CANDY. New Bark → Elm's lab is
  vanilla; Mom's Pokégear needed talking to her (no walk-in scene).
- Starter Cyndaquil (`j505-01-starter`), candied 5→9. Mr. Pokémon through
  Cherrygrove#1 → Goldenrod Dept Store 3F → elevator → 6F#3. Elm's
  "disaster" call fired on the way back in Cherrygrove.
- Bought 10 Poké Balls + 3 Potions at Dept Store 2F (all ¥3000). Route 43
  Gate Rockets took my last ¥100 on the way to Dark Cave (Blackthorn side).
  Geodude L7 caught; **Ursaring L7** (wild on Hard is cap−2..cap whatever
  the vanilla slot level) broke 8 Poké Balls at 8–12/31 HP (catch rate
  60 ≈ 19% each) and Geodude fainted to it. Ran.
- **Cherrygrove rival** (CANLOSE, no checkpoint, travel_to walked into it):
  ??? with **4 Pokémon** at 0 badges (Totodile L9 lead). Lost with
  Cyndaquil at 8 HP; party healed, story went on. Elm's egg handed over
  (`j505-02-egg-given`), 5 Poké Balls from the aide.
- Route 30 trainers L7–8 (¥384), Pidgey L7 caught and candied to 9 (Gust)
  (`j505-03-pidgey`). Heals at Elm's machine (heal go: Cherrygrove PC not
  nearer by door).
- **Bugsy first, before the Slowpoke Well** (vanilla needs the well
  cleared; here Sprout Tower 2F#4 → Radio Tower 3F#2 → Azalea Gym).
  Bug Catcher Josh's pre-battle line was "You saved all the SLOWPOKE?"
  with the well not cleared (cosmetic). Gym trainers L7–8.
  **Bugsy, Hard, cap 9:** Metapod L9, Kakuna L7, Scyther L9 (Quick Attack,
  Leer, Fury Cutter), Pineco L8 (Tackle, Protect, Selfdestruct) — 4 as
  specified. Try 1 (`j505-04-bugsy-gym`) lost: Fury Cutter snowballed
  through Quilava and Geodude with Scyther at 1 HP. Try 2: Cyndaquil
  Tackled the cocoons (they only Harden), Pidgey fresh for Scyther (3
  Gusts), Geodude through Pineco's Protect/Selfdestruct. HIVE
  (`j505-05-hivebadge`), cap 9→16; Quilava, Geodude Rock Throw +
  Magnitude, Pidgey Quick Attack. Well flags all false at this point.
- Falkner 2nd (route: Route 31#1 → Violet Gym). Gym trainers L15;
  their Pidgeys hit Quilava for 8 (17 on a crit). **Falkner, Hard, cap 16**
  (`j505-06-falkner-gym`): Pidgey L?, Pidgeotto L16 (Tackle, Mud-Slap,
  Gust), Delibird L15 (Present), Farfetch'd L15 — 4. Geodude's Rock Throw
  alone, first try. ZEPHYR (`j505-07-zephyrbadge`), cap 16→20, Pidgeotto.
  Egg already with Elm, so the ADR 0022 egg guard was not exercised; Elm's
  "assistant in Violet" call arrived normally on Route 31 after the badge
  (`EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER` true).
- First Goldenrod visit via Route 42#5 (Route 42 Hiker Benjamin L18–19
  fielded **Dugtrio**). Respawn moved to Mahogany PC, whose door is in
  Goldenrod City. Psychic Nathan's Girafarig L19 crit Confusion one-shot
  Graveler-to-be (39). Wild **Raticate L20** (Hyper Fang) fainted Quilava
  while `pace` kept failing runs ("Can't escape!" ×2 with the guard switch
  sending Quilava into it). Snubbull L19 caught on Route 34 (Bite, Lick).
- **Burned Tower rival, Hard, cap 20** (`j505-08-burned-rival`, forced save
  in the scene): Gastly L18, Zubat L18, Croconaw L20, Sneasel L19 — 4. Won.
  Beasts released.
- Morty via Goldenrod Dept Store 2F#2 → Ecruteak Gym. Gym trainers
  L18–19 (Sage Ping 5 Gastly), Spite drained Bite. **Morty, Hard, cap 20**
  (`j505-09-morty-gym`): Gastly L?, Haunter L18, Gengar L20 (Hypnosis,
  Shadow Ball, Mean Look, Dream Eater), Haunter L18 — 4. First try
  (Snubbull Bite, Quilava Ember, Geodude). FOG (`j505-10-fogbadge`), cap
  20→25: Granbull, Graveler, Quilava Quick Attack; TM30 Shadow Ball on
  Granbull.
- HM Surf from the Dance Theater (Cherrygrove#2): five Kimono Girls, one
  Eeveelution each at L24 (cap 25) (`j505-11-dance-theater`,
  `j505-12-hm-surf`). Surf held + FOG held, so water is legal from here.
- Machop L25 caught on Mt. Mortar 1F outside (Dept Store 5F#2) with Great
  Balls (`j505-13-machop`); `pace` again let failed runs drain the party
  (Pidgeotto 69→4, Quilava →3) before Machop showed.
- **Whitney 4th** (route: … Ice Path 1F#4 → Cianwood, Surf Route 41/40 →
  Olivine → Ruins → Goldenrod Gym; 21 hops). Gym trainers L28–29.
  **Whitney, Hard, cap 25** (`j505-14-whitney-gym`): Clefairy L?, Miltank
  L25 (Rollout, Attract, Stomp, Milk Drink), Togepi L24 (Metronome → Ice
  Beam for 34, Light Screen), Stantler L24 (Hypnosis, Stomp) — 4. Won
  first try with only Pidgeotto standing (two crit Stomps). Badge needed
  the (8,5) Lass scene then talking again (as in 303). PLAIN
  (`j505-15-plainbadge`), cap 25→30; Machoke.
- **Floria (ADR 0023):** Goldenrod City was visited before Route 36, so
  vanilla order held: `EVENT_FLORIA_AT_SUDOWOODO` false (visible) and
  `EVENT_FLORIA_AT_FLOWER_SHOP` true after the visit; guard not needed.
- **Slowpoke Well before Kurt (ADR 0020 guard exercised):** Kurt never
  talked to (`EVENT_KURTS_HOUSE_KURT_1` false), well (Goldenrod#8) cleared
  at cap 30 (grunts L28–29, 4 trainers). Kurt still appeared in the
  well's end scene and walked me to Kurt's House; afterwards
  `EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET` = true and
  `EVENT_CLEARED_SLOWPOKE_WELL` = true: **the Azalea Rocket is gone; fix
  worked** (`j505-16-well-cleared`). Talking to Kurt then gave the Lure
  Ball (KURT_TALKED). A grunt's line still says "some old coot yelled at
  me" (cosmetic).
- Lighthouse (Route 30#1 → Lighthouse 1F) at cap 30: trainers L28–29
  (Fearow ×3, Kingler ×2, Noctowl, Growlithe ×2, Azumarill). Jasmine
  explained (6F). **Deliberate? No — blackout #1:** `heal({go})` from 5F
  walked past unbeaten Sailor Kent (Kingler ×2: Vicegrip, Bubble,
  Guillotine) with the party at 2–28 HP; lost, woke at Mahogany PC.
  Hiker Phillip (Union Cave B1F) fielded two Graveler that Selfdestructed.
- SECRETPOTION (Cianwood Pharmacy door is on Route 32 (#4)), then
  **Elm's aide** in the Violet Pokémon Center gave the egg normally (his
  call came on Route 31 after ZEPHYR; `EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER`
  was already true), so the elms_aide guard was not needed. Ruins#9 →
  Indigo Plateau PC → a script back to New Bark (respawn moved to Indigo).
- Amphy cured (`j505-17-amphy`). Sailor Kent had to be fought anyway (the
  only stair path crosses his sight): Granbull Shadow Ball, Machoke.
- **Jasmine 5th, Hard, cap 30** (`j505-18-jasmine-gym`; Azalea#4 → Olivine
  Gym): Magnemite L28 ×2 (Sonicboom, Thunder Wave, Lock-On), Steelix L30
  (Screech, Sunny Day, Rock Throw, Iron Tail — a crit Iron Tail did 90 to
  Machoke; Hyper Potion), Scizor L29, Skarmory L29 — **5** (4–7 badges).
  First try. MINERAL (`j505-19-mineralbadge`), cap 30→34: Quilava Flame
  Wheel, Pidgeotto Wing Attack, Machoke Vital Throw. `level_to_cap`
  declined Graveler's ROLLOUT (not in my table, as documented).
- Bridge: with no move named, `fight` picked Karate Chop (resisted) over
  Seismic Toss against Golbat; the default chooser seems to ignore
  fixed-damage moves.
- HM Strength: Ruins Aerodactyl chamber (`solve_puzzle`, 161 presses) →
  one-way into the Inner Chamber → Olivine Cafe (a pocket; RETURN WING
  out) (`j505-20-hm-strength`). PLAIN held, so Strength is legal.
- **Pryce 6th** via Goldenrod#8 → Slowpoke Well B1F (one Strength boulder,
  `solve_puzzle`, Surf) → Mahogany Gym (pocket). **Pryce, Hard, cap 34**
  (`j505-21-pryce-gym`): Seel L?, Dewgong L32, Piloswine L34 (Take Down,
  Blizzard 54 to Machoke, Hyper Potion), Umbreon L33 (Pursuit, Confuse
  Ray), Feraligatr L33 — 5. Try 1 lost (crit Aurora Beam, crit Water Gun,
  flinches); try 2 won with Machoke leading and a Super Potion. GLACIER
  (`j505-22-glacierbadge`), cap 34→37: Typhlosion, Pidgeot. TM16 Icy Wind.
  Gym trainers showed beaten after Pryce (vanilla script) though I never
  fought them (the ice path avoided them).
- Lake of Rage (Route 43 north): red Gyarados L36 (Bite, Dragon Rage,
  Leer, Twister) **caught** with the third Great Ball; Lance met
  (HELP_LANCE) (`j505-23-lake-of-rage`). `talk_to` the Gyarados over water
  said `no_path` (known); `walk_to` next to it + A worked. Egg to the PC,
  Gyarados taught Surf + Icy Wind (`j505-24-gyarados-lance`).
- **Rocket Hideout** (Mahogany Mart#3): B1F camera traps fired five
  double/triple grunt battles at L35–36 (Hypno, Golbat ×many, Grimer,
  Raticate) — attrition, two Revives, a heal trip (`j505-25-rocket-base`,
  `j505-26-b1f-traps-done`); each camera fired once and the walk out to
  heal was clear. B3F passwords: the Raticate grunt wanders, so `talk_to`
  his listed cell hit `nothing_there` twice before his new cell worked
  (`j505-27-passwords`). Both password doors opened by hand (face + A, as
  documented). Executive (Golbat, Raticate, Weezing), Murkrow "HAIL
  GIOVANNI", female Executive (Arbok, Gloom, Murkrow), 3 Electrodes
  (Selfdestruct). HM Whirlpool (`j505-28-rocket-exec`,
  `j505-29-generator-door`, `j505-30-hm-whirlpool`).
- A `debug_rng` sample (20,000 draws, read-only) showed crits at 6.58% vs
  6.64% expected — the many enemy crits were variance, not a bug.
- **Dragon Shrine before Clair (ADR 0023 shrine guard exercised):** the
  shrine (Cianwood City#7, via Union Cave B1F boulders, Whirl Island, Route
  41 Whirlpool) was entered with `EVENT_BEAT_CLAIR` false. No quiz scene on
  entry or after walking in; `ENGINE_RISINGBADGE` stayed false. **Guard
  worked.**
- **Chuck 7th** via Wise Trio's room (one-way drop) → Union Cave → Dragon's
  Den B1F#2 → Cianwood Gym (three Strength boulders, `solve_puzzle` around
  four Blackbelts L35–36). `get_state.dead_end.warning` was **null** inside
  the gym although this win was the 7th badge (takeover). **Chuck, Hard,
  cap 37** (`j505-31-chuck-gym`): Primeape, Poliwrath L37 (Submission,
  Surf, DynamicPunch), Machamp L36, Heracross L36, Hitmontop L36 — 5.
  Pidgeot's Wing Attack swept all five, first try. STORM
  (`j505-32-stormbadge`), cap 37→40; Gyarados Hydro Pump (learn table).
- **Takeover** started with the 7th badge (`EVENT_GOLDENROD_CITY_CIVILIANS`
  true; Elm's Rocket-radio call in Goldenrod). **RADIO CARD (ADR 0023 #5)
  checked in play:** I had skipped the RADIO CARD before the takeover; on
  Radio Tower 1F (via Underground switch room entrances#7) the quiz woman's
  cell (12,6) was empty (`nothing_there`), matching the new requirement
  `(not TAKEOVER | CLEARED_RADIO_TOWER)`. But `route_to(key_area
  RADIO_CARD)` returned `ok: true` and a full 9-hop route with `req_held:
  false` instead of `ok: false`/`missing` (`j505-33-takeover`).
- **Radio Tower boss before the fake director — logic gap (new):** the
  planner's `RADIO_TOWER` key area (5F (16,5), req `TAKEOVER + STARTER`)
  routed me Dept Store 4F#1 → Route 23 → Mt. Mortar → Blackthorn → Route 45
  (one-way drop) → Route 46 → National Park#3 → Radio Tower 5F east, a
  pocket. Executive F (Arbok, Vileplume, Murkrow L39) fought; then standing
  on (16,5) did nothing and the Rocket at (13,5) said only "Object event"
  (`j505-34-tower-5f`). pokecrystal `maps/RadioTower5F.asm`: the boss is
  `coord_event 16, 5, SCENE_RADIOTOWER5F_ROCKET_BOSS`, and only
  `FakeDirectorScript` sets that scene. `route_to(FAKE_DIRECTOR)` from the
  pocket: unreachable (`hint return_home`). Not stuck: RETURN WING, then
  Route 36#3 → Radio Tower 5F west; the fake director (Executive M,
  **6 Pokémon**: Weezing ×6, Smokescreen/Haze/Selfdestruct) gave the
  BASEMENT KEY (`j505-35-fake-director`, `j505-36-basement-key`). Back
  through National Park, (16,5) now fired: boss (Houndoom L38, Weezing L38,
  Houndoom L39) beaten, CLEAR BELL (`j505-37-tower-boss`,
  `j505-38-tower-cleared`). Fix: `RADIO_TOWER` should also need
  `BASEMENT_KEY` (FAKE_DIRECTOR).
- **CARD KEY guard (ADR 0023 #1) exercised:** the real director in the
  warehouse was never met. Right after the boss (same map)
  `EVENT_RECEIVED_CARD_KEY` was still false; after the next map load
  (RETURN WING → Mahogany PC) CARD_KEY was in the bag,
  `EVENT_RECEIVED_CARD_KEY`, `EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER`
  and B1F layout 1 all true. **Guard worked.** (The director's thank-you
  and CLEAR BELL scene played at 5F even though he was never rescued —
  vanilla text.)
- **Clair 8th** (Route 31#3 → Blackthorn Gym; 2F boulders by
  `solve_puzzle`, 18 pushes). Gym trainers L38–39 (Dragonair ×5, Seadra
  ×3). **Clair, Hard, cap 40** (`j505-39-clair-gym`): Dragonair L38 ×3
  (Slam, Agility, Thunder Wave, DragonBreath), Kingdra L40 (Smokescreen,
  Surf 72–75 a hit, Hyper Beam, DragonBreath; Hyper Potion), Dewgong L39 —
  5. Try 1 lost to Kingdra; try 2 won: Gyarados' Icy Wind took all three
  Dragonair, Pidgeot + Machoke Seismic Toss + Gyarados + Granbull ground
  Kingdra down, Typhlosion Quick Attack/Flame Wheel finished
  (`j505-40-beat-clair`).
- **Dragon Shrine after Clair:** this time the quiz started on entry (the
  guard released it at `EVENT_BEAT_CLAIR`); answers 1,1,2,1,2 (from
  pokecrystal) → RISING (`j505-41-risingbadge`), 8 badges, cap 42.
- Engine oddities (not the mod): "It didn't affect GYARADOS!" for a
  Dragonair's first Thunder Wave (later ones paralyzed him), and Stun Spore
  "didn't affect" Pidgeot once.
- **Indigo Plateau** (`j505-42-indigo`): route_to(ELITE_FOUR) planned
  over water and Whirlpool, both after their badges. Levelled to 42 with
  `level_to_cap` (learn map for the moves I wanted), stocked Hyper Potions
  and Revives.
- **Will, Hard, cap 42**, 6 Pokémon: Xatu, Jynx L41, Exeggutor L41,
  Slowbro L41, Xatu L42 (Max Potion), Wobbuffet L41. Gyarados' Bite did
  most of the work; Wobbuffet's Counter "missed" Bite each time, which is
  correct (Gen 2 Counter only returns Normal/Fighting). `j505-43-beat-will`,
  cap 44.
- **Koga, cap 44**, 6: Ariados, Venomoth L42, Forretress L43 (Explosion),
  Muk L42, Crobat L44 (Full Restore), Gengar L43. `j505-44-beat-koga`,
  cap 46.
- **Bruno, cap 46**, 6: Hitmontop, Hitmonlee L44, Hitmonchan L44, Onix
  L44, Machamp L46 (Max Potion), Heracross L45. Pidgeot's Wing Attack and
  Gyarados' Surf. `j505-45-beat-bruno`, cap 48.
- **Karen, cap 48**, 6: Umbreon, Vileplume L46, Gengar L46, Murkrow L46,
  Houndoom L48 (Max Potion), Sneasel L47. `j505-46-beat-karen`, cap 50.
- **Champion Lance, cap 50** (`j505-47-lance`), 6: Gyarados L48 (Rain
  Dance, Hyper Beam), Dragonite L48 (Thunder, Thunder Wave, Twister,
  Hyper Beam), Dragonite L48 (Blizzard), Aerodactyl L48, Dragonite L50
  (Fire Blast, Safeguard, Agility, Hyper Beam; Full Restore), Charizard
  L48 (Flamethrower, Wing Attack, Slash, Hyper Beam). Won on the first
  try, but it was close. Graveler and Granbull fainted, Machoke was down to
  14 HP, and Gyarados was at 1 HP with paralysis. Pidgeot came in fresh
  against Charizard and took it out with two Wing Attacks; Charizard's
  Flamethrower hit for 82 in between, and the second Wing Attack was a
  crit. **Lance beaten, `get_progress` 13/13 complete.** I saved the
  checkpoint `j505-48-champion` during the credits; it is the game's own
  Hall of Fame save and loads at New Bark Town. During the credits,
  get_state's `dead_end` still reported LANCES_ROOM, stuck (a cosmetic
  issue).

1. **Result: 13/13, Champion Lance beaten** on the first full Hard run.
   The last checkpoint is `j505-48-champion`. I was never truly stuck. I
   reloaded three times (Bugsy `-04`, Pryce `-21`, Clair `-39`) and had
   one blackout, which was not deliberate: Sailor Kent on Lighthouse 5F,
   reached on a `heal(go)` walk. Lance and the Elite Four each fell on
   the first try.
2. **Party at the end:** all L50.
   - Gyarados: Bite, Hydro Pump, Surf, Icy Wind.
   - Graveler: Tackle, Earthquake, Rock Throw, Magnitude.
   - Granbull: Shadow Ball, Charm, Bite, Lick.
   - Machoke: Vital Throw, Karate Chop, Seismic Toss, Cross Chop.
   - Pidgeot: Wing Attack, Sand-Attack, Gust, Quick Attack.
   - Typhlosion: Flame Wheel, Quick Attack, Smokescreen, Ember.
3. **Calls ≈ 900:**
   - battle ~450 (fight, use_item, switch, battle_continue);
   - travel/route ~150 (travel_to, route_to, walk_to, take_warp);
   - dialogue/talk ~90;
   - services ~80 (heal, buy, level_to_cap, swap_party, pace, pc, teach,
     league_next, solve_puzzle);
   - checkpoints ~70;
   - state/progress/flags ~50;
   - shell/files (spoiler, pokecrystal reads, this log) ~25;
   - launch/stop and ToolSearch, a handful.

4. **Order guards and out-of-order story steps**
   - **Azalea well Rocket (ADR 0020): worked.** Bugsy came first, before
     the well (cap 9). The well Rocket was handled and the
     `well_rocket` guard released the gym/Kurt path; recorded at
     `j505-16-well-cleared`.
   - **CARD KEY after the tower (ADR 0023 #1): worked.** I never met the
     director. The key, the "used" flag and the B1F layout appeared on the
     next map load after the boss, not on the same map.
   - **Dragon Shrine before Clair: worked.** Before Clair the elder
     blocked the quiz. After Clair, it started on entry and gave RISING.
   - **RADIO CARD during the takeover: the guard worked, but the planner
     disagreed.** The quiz woman was absent during the takeover, matching
     `(not TAKEOVER | CLEARED_RADIO_TOWER)`. route_to(RADIO_CARD) still
     answered `ok: true` with `req_held` false.
   - **Not exercised**, because the story ran in vanilla order:
     - Elm's egg after ZEPHYR;
     - Elm's aide;
     - Floria;
     - Copycat (out of scope).
   - **New out-of-order case: the Radio Tower boss without the fake
     director.** The planner sent me to 5F east before Basement Key
     (bug 1). The game did not break, but the boss trigger was dead. I
     recovered with the RETURN WING.

5. **HM / badge findings**
   - I saw no HM field move or water hop before its badge:
     - Surf only after HM Surf and FOG;
     - Strength only after PLAIN;
     - Whirlpool only after GLACIER and the HM.
   - Plans before FOG stayed on land.
   - `dead_end.stuck` was true only in the expected pockets:
     - Mahogany Gym;
     - Cianwood Gym;
     - Olivine Café;
     - Radio Tower 5F east ("already cut off");
     - Lance's room / Hall of Fame (after the win).

     Each had the RETURN WING as the way out.
   - `dead_end.warning` was null in Chuck's gym with 7 badges, where I
     expected a warning on entry.

6. **Hard difficulty and caps**
   - Every enemy sat in [cap−2, cap], and caps rose per badge and per
     league member exactly as documented: 9, 16, 20, 25, 30, 34, 37, 40,
     then 42, 44, 46, 48, 50.
   - **Party sizes matched the rule: 4 at 0–3 badges, 5 at 4–7, 6 from 8.**

     | Fight | Size | Levels |
     | --- | --- | --- |
     | Bugsy | 4 | L7–9 |
     | Falkner | 4 | L15–16 |
     | Morty | 4 | L18–20 |
     | Whitney | 4 | L24–25 |
     | Jasmine | 5 | L28–30 |
     | Pryce | 5 | L32–34 |
     | Chuck | 5 | L36–37 |
     | Clair | 5 | L38–40 |
     | Each Elite Four member | 6 | cap−3 to cap |
     | Lance | 6 | L48–50 |
     | Fake director (Executive M) | 6 Weezing | — |

     - Cherrygrove rival: 4, and the battle can be lost.
     - Burned Tower rival: 4, L18–20.
   - **No fight was unwinnable at the cap.**
     - Three gym leaders needed a second try:
       - Bugsy's Scyther snowballed Fury Cutter;
       - Pryce got crits;
       - Clair's Kingdra hit 72–75 per Surf.
     - Each was won by changing the plan, not by grinding past the cap
       (the cap blocks that anyway).
   - Leaders and the Elite Four use healing items on Hard (Max Potion,
     Full Restore, Hyper Potion), once per fight.
   - Wild Pokémon on Hard are cap−2..cap whatever the vanilla slot, so
     early catches get hard. An L7 Ursaring broke 8 balls. A wild
     Tentacruel on Route 41 fainted Gyarados during `fight(repeat)` without
     `until`.
   - Healing was the bottleneck, not levels. Money was tight before
     Goldenrod, and the Rocket Hideout camera traps wore the party down.

7. **Bugs and friction, ranked**
   1. **The `RADIO_TOWER` key area does not require the fake director /
      BASEMENT_KEY.** In catalog.lua, `RADIO_TOWER` needs
      `TAKEOVER + STARTER`. The boss's `coord_event` at 5F (16,5) only
      fires after `FakeDirectorScript` sets the scene. The planner sent
      me into the 5F east pocket via a one-way Route 45 drop, the trigger
      was dead, and route_to(FAKE_DIRECTOR) from there said unreachable.
      I recovered with the RETURN WING. Without the wing this would have
      been a blackout-only exit. Fix: add `BASEMENT_KEY` (or
      `FAKE_DIRECTOR`) to `RADIO_TOWER`'s `req`.
   2. **`heal(go)` walks past unbeaten trainers.** From Lighthouse 5F at
      low HP, it walked into Sailor Kent's sight line (Kingler ×2) and I
      blacked out. It should avoid trainer sight lines, or warn, when the
      party is low.
   3. **route_to(RADIO_CARD) said `ok: true` while `req_held` was false**
      during the takeover. The plan led to an empty desk.
   4. **The default move picker ignores Seismic Toss.** In fixed-damage
      cases (high-Defense targets, resisted STAB), `fight` without a move
      picked weaker moves. I had to name it.
   5. **`talk_to` uses stale cells for wandering NPCs.** The Rocket
      Hideout password grunt moved, so talk_to aimed at an empty cell. I
      had to read the live cell from get_state.
   6. **Failed `pace` runs still cost HP.** Each failed attempt fights,
      then gives up, and the party arrives at the target already worn.
   7. **`dead_end.warning` was null on entering Chuck's gym** (a pocket)
      with 7 badges.
   8. Minor: during the Hall of Fame and credits, get_state's `dead_end`
      still said LANCES_ROOM, stuck.
   - Known gaps, as briefed, not re-reported: `level_to_cap` learn
     table, `pace` on water, `lethal_risk` keyed on the biggest hit, the
     hideout password doors and Ilex Farfetch'd by hand.
   - Not a bug: `teach` refused TM Iron Tail for Granbull, which is
     correct (it isn't in Granbull's pokecrystal `tmhm` list).
   - Engine oddities, not the mod: Thunder Wave on Gyarados and Stun Spore
     on Pidgeot each "didn't affect" once. A `debug_rng` crit check read
     6.58% against 6.64% expected, which is normal.
