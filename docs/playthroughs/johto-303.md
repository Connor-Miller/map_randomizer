# Johto playthrough, seed 303 (hm_free, medium)

A frozen end-to-end run to check that an accepted seed can be finished, and
in particular that the logic never expects you to cross water or use an HM
field move before you hold that HM's badge (Surf/FOG, Whirlpool/GLACIER,
Waterfall/RISING, Cut/HIVE, Strength/PLAIN, Fly/STORM). It also tries the
MEDIUM difficulty with the stretched level caps (gyms by order fought: 9, 16,
20, 25, 30, 34, 37, 40; league 42, 44, 46, 48, 50; on Medium every enemy sits
between the previous cap + 1 and the current cap).

- **Scope** `johto` (goal Champion Lance, 13 battles in any order).
- **Seed** input 303, derived 303 (attempt 1); 11 spheres, 0 strandings.
  Spoiler: `luajit tools/seed.lua 303 --scope johto`. Spheres: Whitney 1;
  Bugsy, Pryce 2; Falkner, Chuck 3; Clair 4; Jasmine 5; Morty 6; league 7.
- **Options** LEVEL SCALING on, LEVEL CAP on, FIELD MOVES badge only
  (`hm_free`), DIFFICULTY medium, NPC MARKERS on.
- **Launch** identity `crystal-run3`, port 8773, background.
- **Frozen at** 96b7914 (mod and tools; nothing edited but this log).
- **Rules** no `debug_teleport`, `debug_party`, `debug_give` or `debug_map`;
  no data or flag edits. Checkpoints are named `j303-<nn>-<label>`.

## Segment 1 (seed 303, new game, frozen at 96b7914)

1. **Result: 7 leaders (7/13), then truly blocked; Morty and the league are
   unreachable on this save.** Launch confirmed seed 303, `logic_version`
   2026-11-30.13, `hm_free` true, cap on at 9; bag PERMAREPEL, RETURN_WING,
   SUPER_RARE_CANDY. Order: Whitney, Bugsy, Pryce, Falkner, Chuck, Clair
   (+ RISING), Jasmine. Last checkpoint **`j303-22-mineralbadge`** (Olivine
   Gym, 7 badges); the block is shown from `j303-20-blocked-kurt`. Game
   stopped gracefully; no `love` process left on 8773. 8 deliberate
   blackouts, 1 reload (`-07`, for the Route 45 trip; none in a gym).

Notes in order:

- Starter Totodile (`j303-01-starter`), candied 5→9 (Rage).
- Mr. Pokémon through a Victory Road pocket (route_to warned CUT OFF, heal
  inside, respawn home); deliberate blackout #1 from VICTORY_ROAD, then Elm's
  egg. Caught Graveler L2 in Victory Road (`-02-graveler`), candied to 9.
- **Whitney** (`-03-whitney-gym`, `-04-plainbadge`), 1st gym, cap 9: Clefairy
  L7, Miltank L9 (Growl, Defense Curl, Rollout, Attract). Graveler's Rock
  Throw, first try. Badge needed the (8,5) coord scene, then talking again.
  Cap 9→16. Gym trainers L2–5.
- `get_state.dead_end.stuck` true in GOLDENROD_GYM ("no way back on foot");
  route_to(BUGSY/PRYCE) from there said `missing [CUT, SURF]` with **no**
  blackout hint, while route_to(NEW_BARK_TOWN) and route_to(BUGSY, assume
  [BICYCLE, RADIO_CARD, CLEARED_SLOWPOKE_WELL, HM_SURF, MET_FLORIA]) gave
  `hint: blackout_only`. Real reason: Bugsy needed CLEARED_SLOWPOKE_WELL
  (Azalea door #5), which the from-here plan never named.
- Bought balls/potions at the Dept Store, then `pace` in Ilex Forest for
  Psyduck: 25 encounters, all run from, but the run failures left Graveler
  at 1/48 (pace has no HP stop for non-poison damage). Deliberate blackout #2.
- Slowpoke Well (`-05-slowpoke-well`): 4 grunts L10–12 (window 10–16 at 1
  badge). Ends in Kurt's house, a pocket (exit to Whirl Island B1F, Bugsy
  needs STRENGTH from there): deliberate blackout #3.
- **Bugsy** (`-06-bugsy-gym`, `-07-hivebadge`), 2nd gym, cap 16: Butterfree,
  Beedrill L14, Scyther L16. Rock Throw sweep. Cap 16→20; Croconaw.
- Pryce try 1 from `-07`: route_to(PRYCE) warned "CUT OFF: one-way drop on
  ROUTE_45 ... no heal point after it". I didn't heal first, got mauled by
  Blackbelt Kenji (Machoke L17) and Sage Chow's L17 Bellsprouts past the
  drop; reloaded `-07`. My mistake, the warn was right (`heal({go})` after
  the drop: `no_route`, route_to nearest HEAL: `blackout_only`).
- Team building: caught Machop L17 (Mt. Mortar 1F outside), Azalea rival
  (Gastly 17, Zubat 19, Bayleef 20; no checkpoint before it, it fired
  mid-travel) won (`-08-machop-rival`), Growlithe L18 on Route 37 (Roar
  ended three tries). `pace` again let run failures drain HP (Graveler
  58→11).
- HM Surf from the Kimono Girls (all L17) with **no FOG badge**
  (`-09-hm-surf`); taught to Croconaw. route_to(PRYCE) then said
  `help.SURF: "needs the FOG badge"`, `missing [SQUIRTBOTTLE, SURF]`: correct,
  it never planned water before FOG.
- Dance Theater region is a pocket (heal at Route 32 PC inside, not a safe
  Center): deliberate blackout #4 from Ilex Forest after shopping.
- **Pryce** (`-10-pryce-gym`, `-11-glacierbadge`), 3rd gym, cap 20: Seel L17
  (Rest), Dewgong L19, Piloswine L20. Growlithe Bite, Machop Karate Chop,
  Croconaw Surf. First try. Cap 20→25. Mahogany Gym is a pocket
  (route_to: blackout_only): deliberate blackout #5.
- Cherrygrove rival (Bayleef L21 alone) on the way to Falkner.
- **Falkner** (`-12-falkner-gym`, `-13-zephyrbadge`), 4th gym, cap 25: two
  Pidgeotto L25 (Mud-Slap, Gust, Tackle). Graveler's Rock Throw. Cap 25→30.
  Gym trainers L21. Machoke, Feraligatr.
- HM Strength (Olivine Café, sage gauntlet L26). `heal({go})` used the
  last two plain Potions "on the way" on a poisoned Growlithe.
- **Chuck** (`-14-chuck-gym`, `-15-stormbadge`), 5th gym, cap 30. Cianwood
  boulders: `solve_puzzle({4,2})` with hm_free Strength (Feraligatr shown as
  user, never taught it), 3 trainer interruptions. Primeape L30 (one crit
  Surf), Poliwrath L30 (DynamicPunch, Submission, Surf, Doubleslap) took
  Machoke to 0; Feraligatr's resisted Surf finished it. First try. Cap
  30→34. Taught TM16 Icy Wind to Feraligatr.
- **Clair** (`-16-clair-gym`, `-17-beat-clair`), 6th gym, cap 34: Dragonair
  ×3 L31, Kingdra L34 (Smokescreen, Surf, Hyper Beam, DragonBreath, a Hyper
  Potion). Won first try but only Machoke stood at the end: Kingdra's
  recharge turns paid for a Revive and Super Potions, Seismic Toss ×4. The
  hardest fight so far. Blackthorn 2F boulders: `solve_puzzle()` 18 pushes,
  2 trainer interruptions; travel_to stopped with `manual_step` on 2F first
  (no pocket). Cap 34→37 on the win.
- Blackthorn Gym after Clair: RISING only after a whiteout (`black_out` in
  the gym: `no_way_to_lose`, travel to ROUTE_43 then `black_out`: blackout
  #6). Dragon Shrine quiz answered by label in one `advance_dialogue`
  (`-18-risingbadge`).
- Jasmine's errand: lighthouse trainers L35–37, Jasmine talk, SecretPotion
  (Cianwood Pharmacy is in the Ecruteak/Victory Road pocket: blackout #7
  from ROUTE_37, `-19-secretpotion`).
- **TRUE BLOCK (logic bug): KURT_TALKED is lost forever.** route_to(MORTY)
  needs RELEASED_BEASTS; BURNED_RIVAL/BEASTS need Burned Tower 1F, whose only
  door is AZALEA_TOWN#6 (31,7), gated by `obstacle(AZALEA_TOWN, {31,9},
  KURT_TALKED)` (catalog.lua:222). Even `assume [SQUIRTBOTTLE, SURF,
  WHIRLPOOL, CUT, WATERFALL, TAKEOVER, CLEAR_BELL]` leaves `missing
  [KURT_TALKED]`. held.lua maps KURT_TALKED to
  `EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET`, which pokecrystal sets only in
  Kurt1's **first** branch (KurtsHouse.asm:46, well not yet cleared). This
  layout let me clear Slowpoke Well from ICE_PATH_B3F#1 (via the Goldenrod
  Dept Store / Route 36 gate) without ever meeting Kurt first, so Kurt's
  talk went to `.ClearedSlowpokeWell` (Lure Ball) and later to `.GotLureBall`;
  the flag stays false. Checked live: `walk_to(31,7)` in Azalea →
  `no_path`, `blocked_by_npc` (31,9) "It's unsafe to go in there, so I'm
  standing guard."; talking to Kurt again (`j303-20-blocked-kurt`, Kurt's
  House) → apricorn text only, flag still false. The spoiler has SLOWPOKE_WELL
  in sphere 1 and KURT in sphere 3, i.e. the logic believes Kurt can be
  talked to any time after the well. Morty, and so the Elite Four, cannot be
  reached on this save. Fix belongs in the logic: either KURT must precede
  SLOWPOKE_WELL (or the well's clear must also set the flag / hide the
  Rocket), or KURT_TALKED should read a flag the post-well branch sets.

2. **Party at the end:** all at the cap of 40. Graveler (Tackle, Defense
   Curl, Rock Throw, Magnitude), Machoke (Low Kick, Seismic Toss, Vital
   Throw, Karate Chop), Growlithe (Bite, Roar, Ember, Flame Wheel),
   Feraligatr (Bite, Surf, Icy Wind, Water Gun). Respawn is still home: no
   safe Center was ever set (Route 32, Olivine PCs both "not one of the
   mod's safe Centers"), so RETURN WING was never usable.
3. **Calls ≈ 360:** battle ~120 (fight ~75, use_item ~25, switch ~17),
   travel ~85 (travel_to ~50, route_to ~30, walk_to/take_warp ~6),
   dialogue ~37, services ~60 (black_out 10, heal 9, level_to_cap 9,
   buy 8, solve_puzzle 8, pace 7, swap_party 10, teach 2), checkpoints 23,
   state/flags/progress 6, shell/files ~15, launch/stop 2, ToolSearch 2.

4. **HM / badge findings**
   - The logic never asked for water or an HM before its badge. HM Surf was
     held from sphere 1 (Kimono Girls, taught to Croconaw) and every plan
     kept `help.SURF: "needs the FOG badge"`; no walk ever surfed. Whirlpool
     never came up (no HM). Strength was used only after PLAIN + HM04, and
     hm_free worked: Cianwood, Blackthorn 2F and Whirl Island B1F boulders
     all pushed with nobody taught Strength. Cut (HIVE) and Waterfall
     (RISING) never came up in a plan before their badges.
   - The one true block is not water or an HM: it is the Kurt story flag
     (bug 1).
   - `dead_end.stuck` true in GOLDENROD_GYM ("no way back on foot"); left by
     blackout. Other pockets left by blackout (all `hint: blackout_only`
     except where noted): Victory Road/Mr. Pokémon, Goldenrod Gym, Kurt's
     House ×2, Dance Theater/Ecruteak region, Mahogany Gym, Blackthorn Gym,
     Cianwood Pharmacy. Never truly stuck in a pocket.

5. **Medium difficulty and caps** (gyms by order fought, cap at the fight):
   - Whitney (cap 9): gym trainers L2–5, Clefairy 7, Miltank 9.
   - Bugsy (cap 16): trainers/wilds L10–12, Butterfree, Beedrill 14, Scyther 16.
   - Pryce (cap 20): wilds/trainers L17–20, Seel 17, Dewgong 19, Piloswine 20.
   - Falkner (cap 25): trainers L21–24, Pidgeotto ×2 25.
   - Chuck (cap 30): trainers L26–28, Primeape, Poliwrath 30.
   - Clair (cap 34): trainers L31–33, Dragonair ×3 31, Kingdra 34.
   - Jasmine (cap 37): trainers L35–37, Magneton 35, Magneton, Steelix 37.
   - Every enemy sat in [previous cap + 1, cap] for gyms 2–7 (gym 1 floors
     at 2). Each badge raised the cap as listed; Clair's cap rose on the win
     (34→37) before RISING, and RISING itself added nothing. The lowest
     levels seen sat exactly on the floor (Pryce's Seel and Sage Chow's
     Bellsprouts at 17 = 16 + 1; Chuck's gym trainers at 26 = 25 + 1).
   - No fight felt unwinnable at the cap, but Medium is clearly harder than
     the 4242 runs: Clair's Kingdra (Hyper Beam, Hyper Potion) and Chuck's
     Poliwrath (DynamicPunch) each took the party down to one Pokémon, and
     Medium trainers with three L35–37 Pokémon cost Super Potions on every
     floor of the lighthouse. Wild Pokémon at the top of the window also
     hurt in `pace` (bug 4).

6. **Bugs and friction, ranked**
   1. **Blocker, logic: KURT_TALKED can be lost for good.** Details above
      (Kurt notes). Slowpoke Well is reachable from ICE_PATH_B3F#1 in this
      layout; clearing it before ever talking to Kurt means
      `EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET` is never set
      (KurtsHouse.asm:46 is the only setter), the Azalea Rocket at (31,9)
      stays, and AZALEA_TOWN#6 (Burned Tower 1F, the only way to the
      Beasts) is closed. BEASTS → MORTY → FOG → SURF → ELITE_FOUR all hang
      off it. The planner keeps listing `missing [KURT_TALKED]` /
      `[RELEASED_BEASTS]` / `[SURF]` with no `stuck` hint, and
      `travel_to({key_area:"KURT"})` "arrives" and the talk succeeds
      without granting anything.
   2. **route_to from a pocket hid the real missing requirement.** In
      GOLDENROD_GYM, route_to(BUGSY/PRYCE) said `missing [CUT, SURF]` with
      no blackout hint; route_to(NEW_BARK_TOWN) did give `blackout_only`.
      The real gate was CLEARED_SLOWPOKE_WELL on AZALEA_TOWN#5, which only
      showed after the blackout. Same shape from the pharmacy: the plan
      listed SQUIRTBOTTLE/SURF while the answer was "black out".
   3. **`heal({go:true})` used items it didn't need to**: it spent the last
      two Potions "on the way" for a poisoned Growlithe 1 hop from the heal
      house. It also once healed 13 hops away (Route 26 heal house) when
      Olivine PC was nearer the next goal; fine, but long.
   4. **`pace` ignores damage from failed runs.** Ilex Forest (25
      encounters) left Graveler at 1/48 and Mt. Mortar left it at 11/58;
      only poison has an HP guard (`hp_guard`). A wild that outlevels or
      outspeeds the lead can faint it during a species hunt.
   5. **`fight(repeat)` with a named move stops on every `enemy_switched`**,
      including the trainer's plain next send-out after a faint (Sage Nico,
      Clair), so a 3-Pokémon trainer costs 3 calls. Without a name it goes on.
   6. **`level_to_cap({learn:"no"})`** is rejected by the MCP schema
      ("Invalid input at learn") though the description lists "no"; calling
      it with no `learn` works.
   7. **Growlithe's Roar** ended three catch attempts in a row; the tools
      did fine, but a Medium-level wild Growlithe at the window's top was
      hard to catch with Poké Balls (4 balls, 3 encounters).
   8. **Rival scenes** (Azalea, Cherrygrove) fire mid-`travel_to` with no
      checkpoint chance, as in earlier runs.
   9. **Known frictions held:** Whitney's badge needs the (8,5) coord scene
      (walk onto it, then talk); `solve_puzzle` was interrupted by gym
      trainers 5 times (each one call to fight, one to resume); the Route
      43 toll was paid and reported (`tolls_paid`).

## Segment 2 (resumed on ad06b76)

Same launch (identity `crystal-run3`, port 8773, seed 303, scope `johto`,
scaling/level_cap/hm_free on, difficulty medium, npc_markers on). Mod and
tools frozen at ad06b76; nothing edited but this log.

Notes in order:

- Launch: `logic_version` 2026-12-01.15 (new game screen). On loading a save
  `seed.logic_version` reads the save's 2026-11-30.13 and `layout_check`
  `{beatable: true, from 2026-11-30.13, logicVersion 2026-12-01.15,
  strandings 0}`; **no `layout_warning`** on either checkpoint.
- **Well Rocket guard (ADR 0020) worked.** `j303-20-blocked-kurt` (Kurt's
  House): straight after load, `EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET` true
  (with `EVENT_CLEARED_SLOWPOKE_WELL` true); in Segment 1 it stayed false on
  this very save. `wellRocketGuard` is not shown by get_state, and
  `debug_exports({set:{}})` only returns `{set: []}` (it writes, it does not
  read), so `fired`/`on` could not be seen; no log file found under the
  identity's LOVE folder. route_to(MORTY) from Kurt's House (a pocket) said
  only `unreachable` with no `missing` (see bugs).
- `j303-22-mineralbadge` (Olivine Gym, 7 badges, cap 40, band 38–40): flag
  also true on load. route_to(MORTY) now `missing [RELEASED_BEASTS]`;
  route_to(BEASTS) `missing [BURNED_RIVAL]`, plan through AZALEA_TOWN#6
  (31,7) with warn "uses CLEARED_SLOWPOKE_WELL; uses WELL_ROCKET_GONE".
  `heal({go})` (Elm's lab machine, 10 hops), travel_to(AZALEA_TOWN) (wilds
  Pidgeot/Furret L40 on Route 29), `walk_to(31,8)` arrived through the
  Rocket's old cell (31,9): **he is gone**. `j303-23-rocket-gone`. Took
  AZALEA_TOWN#6 (31,7) → BURNED_TOWER_1F (9,15), Eusine's scene starts.
- Eusine's scene, then the Burned Tower rival on 1F (Haunter L40,
  Magneton L38, Golbat L40, Meganium L40; window 38–40 at 7 badges): won,
  Graveler fainted to Golbat's Bite, Feraligatr's Icy Wind finished
  Meganium. travel_to(BEASTS) on B1F: the Beasts scene played (no text
  pages), `RELEASED_BEASTS` held. No checkpoint before the rival (not a gym).
- route_to(MORTY) then `ok`, 6 hops via Azalea → Route 33 → Route 29 →
  Cherrygrove#3 = ECRUTEAK_GYM. Ecruteak Gym trainers: Sage Ping (5 Haunter
  L38), Sage Jeffrey (Haunter 38), Medium Martha (Haunter 38/40/40); Curse
  and paralysis from Lick cost two trips to Elm's lab (`heal({go})`, 4
  hops each). Medium Grace never battled (walked round; get_state lists
  her beaten).
- **Morty** (`j303-24-morty-gym`, `-25-fogbadge`), 8th gym, cap 40: Haunter
  L40, Haunter, Gengar L40 (Hypnosis, Shadow Ball, Mean Look, Dream
  Eater), Haunter. Feraligatr's Surf one-shots each; Curse ticks forced a
  switch to Graveler for the last Haunter (Magnitude). First try. FOG; cap
  40→42, band 41–42; beaten trainers now display rescaled 41–42.
- `level_to_cap` with the default `learn` declined Graveler's EARTHQUAKE
  (L42); reloaded `-25` and ran it with `learn {EARTHQUAKE: 1}` (Tackle
  out). One reload, no fight involved.
- route_to(ELITE_FOUR) after FOG: 8 hops, Cherrygrove#4 → Whirl Island SW
  → Route 26 → Route 27 (warn "uses SURF" on two hops, the first plan
  that ever used water, after FOG) → Olivine#8 → Violet#6 =
  INDIGO_PLATEAU_POKECENTER_1F. Wilds Kingler/Tentacruel L42. One hop
  `blocked` by a wandering Lass at Violet (28,30); calling again went on.
  Healed at Indigo: **respawn now INDIGO_PLATEAU_POKECENTER_1F (last safe
  Center)**, the first safe Center of the run. Bought 8 Hyper Potions, 4
  Full Heals.
- **League attempt 1 (from `j303-26-indigo-will`, 4 Pokémon, cap 42).**
  Will (cap 42; Xatu, Jynx, Exeggutor, Slowbro, Xatu, all L42): first try
  lost Growlithe and Graveler to Jynx (Psychic 85 on Growlithe, Ice Punch
  OHKO on Graveler); reloaded `-26`. Second try won with Feraligatr alone
  (Bite/Surf, 3 Hyper Potions, Jynx crit Psychic 110). `-27-beat-will`.
  **Cap moved 42→44 on Will's win** (band 43–44), as ADR 0012's amendment
  says. `level_to_cap` with `learn {CROSS_CHOP: 1}` (Machoke). Candy also
  raises a fainted Pokémon's HP by its level-up gain (Graveler 0→5 after
  Koga), vanilla Rare Candy behaviour.
  Koga (`-28-koga`, cap 44; Ariados, Venomoth, Forretress, Muk, Crobat,
  L44): Graveler's Earthquake/Rock Throw for three (Forretress Exploded
  on it), Feraligatr Surf/Icy Wind for Muk and Crobat. `-29-beat-koga`,
  **cap 44→46**. Bruno (`-30-bruno`, cap 46; Hitmontop L45, Hitmonlee
  L45 …): Hitmonlee outspeeds everything I had and its Hi Jump Kick did 74
  to Machoke and 47 to Feraligatr, so each potion only bought one turn;
  Machoke fell. With no healing between rooms and ~2 Hyper Potions left I
  judged the rest (Karen, Lance) out of reach with four Pokémon and went
  back to `-26` to add a fifth.
- **Team building (back at `-26`).** route_to(catch=DODUO): Route 27 grass
  40% (morn/day). **pace bug:** from (46,4) at the grass edge, `pace
  {species: [DODRIO, DODUO]}` walked the water (Surf now usable) and
  returned 20 Tentacruel (`encounters_done`); from (49,4) inside the grass
  it found Dodrio. Medium wild Dodrio L42 (Fury Attack, Tri Attack, Rage,
  Drill Peck) is dangerous: it fainted Feraligatr (Drill Peck) and Machoke
  (crit Tri Attack, 105 HP) in two tries. Seismic Toss (42 fixed) twice
  put it at 18–33 HP; **18 balls missed** (5 Great + 2 Poké + Lure, then
  reload, 4 Ultra + 5 Great + 1 Poké) before a Poké Ball caught it (~21–28%
  each by the Gen 2 formula in gen1recomp `battle/gen2/Catching.lua`; the
  mod has no catch hook; just bad luck, ~2%). Cooltrainer Megan (Venusaur
  ×3 L41) on the way back. `heal({go, centers_only})` picked Cianwood
  (respawn moved there); healed again at Indigo to put respawn back.
  Dodrio's max HP read 110 after the heal and 112 after a swap_party.
  `j303-31-indigo-dodrio` (5 Pokémon, 10 Hyper, 9 Super, 4 Revive, 5 Full
  Heal, ¥499).
- **League attempt 2 (from `j303-31-indigo-dodrio`, 5 Pokémon).** Will
  (Xatu now L41, the rest L42): Xatu's crit Psychic left Feraligatr at 7;
  sacrificed it for a free switch, Dodrio (faster than Jynx) one-shot Jynx
  with Drill Peck, a crit Psychic from Exeggutor fainted Dodrio, Growlithe
  (faster than Exeggutor) finished it; Slowbro and the last Xatu took
  Growlithe, Machoke (one Psychic, 126 HP) and Graveler; a Revive on Dodrio
  as Graveler fell gave a free switch-in and Drill Peck won it. Four fainted
  for one win. `-32-beat-will`, cap 42→44; `level_to_cap` lifts each
  fainted Pokémon to 4–6 HP.
  Koga (`-33-koga`, L43–44): Ariados' Giga Drain (4×) took Graveler to 23,
  Earthquake still won; Graveler sacrificed to Venomoth for a free Dodrio
  (one Drill Peck); Forretress Exploded on a 4-HP Growlithe; Feraligatr
  Surf/Icy Wind for Muk (Full Restore, Minimize) and Crobat. `-34-beat-koga`,
  cap 44→46.
  Bruno (`-35-bruno`, Hitmontop L45, Hitmonlee L45, Onix L46, Hitmonchan
  L45, Machamp L46): Dodrio led and outsped all but Mach Punch; one Drill
  Peck each for Hitmontop, Hitmonlee, Hitmonchan and Machamp (146 HP);
  Feraligatr's Surf for Onix. Hi Jump Kick still did 82 to Dodrio (resisted),
  Dodrio ended on 1 HP. `-36-beat-bruno`, cap 46→48 (window 47–48).
  `level_to_cap` reloaded once from `-36` to take Graveler's EXPLOSION
  (over Defense Curl) for Lance. `-37-karen`.
  Karen (`-37-karen`, Umbreon L47, Vileplume L47, Gengar L48 (Destiny Bond
  unused), Murkrow L48, Houndoom L48): Machoke's Karate Chop (crit) for
  Umbreon, Growlithe's Flame Wheel for Vileplume, then Bite on Gengar
  (Karen Max Potion) until a crit Lick; Graveler's Earthquake finished
  Gengar and Rock Throw took Murkrow; Houndoom's Flamethrower fainted
  Machoke, Bite flinches and faints took Feraligatr; Dodrio (7 HP)
  outsped Houndoom (5 HP). `-38-beat-karen`, cap 48→50 (window 49–50).
  Four Hyper Potions, a Full Heal and two Super Potions before Lance.
- **Champion Lance** (`-39-lance`, cap 50; Gyarados L49, Dragonite ×3 L50,
  Aerodactyl L50, Charizard L50): Dodrio led (two Drill Pecks for
  Gyarados, which spent its turn on Rain Dance); Graveler came in on
  Dragonite #1 (Thunder "doesn't affect"), two Rock Throws, Lance's Full
  Restore, then Explosion. Dragonite #2 (Thunder Wave, Hyper Beam):
  Feraligatr's Icy Wind (108 a hit) through paralysis. Aerodactyl's Wing
  Attack (106) and AncientPower one-shot Machoke and Growlithe; one Surf
  from the Hyper-Potioned Feraligatr. Charizard Hyper Beamed into a Surf
  (9 HP left), Lance switched to Dragonite #3 (Safeguard, crit Hyper Beam
  fainted Feraligatr); revived Feraligatr in its recharge turn as a
  backup, then Dodrio's Drill Peck ×3 and one more for Charizard. **Lance
  beaten, `get_progress` 13/13 complete.** Hall of Fame save
  `j303-40-champion`. Game stopped gracefully; no `love` process left on
  8773.

1. **Result: 13/13, Champion Lance beaten.** Last checkpoint
   `j303-40-champion` (Hall of Fame). The Azalea Rocket was gone on both
   loads (ADR 0020 guard), so the Segment 1 block is fixed. Never truly
   stuck in Segment 2. Reloads: 6 (`-26` ×4 for Will / the Dodrio catch,
   `-25` and `-36` to take a move `level_to_cap` declined). No deliberate
   blackouts in Segment 2.
2. **Party at the end:** all L50. Dodrio (Fury Attack, Tri Attack, Rage,
   Drill Peck), Machoke (Cross Chop, Seismic Toss, Vital Throw, Karate
   Chop), Feraligatr (Bite, Surf, Icy Wind, Water Gun), Growlithe (Bite,
   Roar, Ember, Flame Wheel), Graveler (Earthquake, Explosion, Rock Throw,
   Magnitude).
3. **Calls ≈ 260 in Segment 2:** battle ~150 (fight ~95, use_item ~35,
   switch ~20), travel ~15, dialogue ~15, services ~35 (heal 9,
   level_to_cap 8, buy 5, swap_party 9, pace 3, league_next 9), checkpoints
   ~30, state/progress/route ~15, shell/files ~10, launch/stop 2,
   ToolSearch 2.

4. **HM / badge findings (Segment 2)**
   - No water and no HM field move before its badge. Every plan before FOG
     stayed on land (Burned Tower, Ecruteak Gym via Cherrygrove#3). The
     first water hops came after FOG: route_to(ELITE_FOUR) warned "uses
     SURF" on Whirl Island SW → Route 26 and Route 27 → Olivine.
   - No `dead_end.stuck` in Segment 2 except the expected one on
     `j303-20-blocked-kurt` (Kurt's House, "no way back on foot"), the
     Segment 1 pocket. route_to(MORTY) from there said only `unreachable`
     (no `missing`, no `hint`) where from `-22` it said `missing
     [RELEASED_BEASTS]`.
   - No wrong plans in Segment 2. `heal({go, centers_only})` from Route 27
     chose Cianwood (2 hops), which moved the respawn off Indigo until a
     second heal there.

5. **Medium difficulty and caps**
   - Burned Tower rival at 7 badges (cap 40): L38–40. Morty (cap 40):
     gym trainers L38–40, Haunter/Gengar L40. Every enemy in [38, 40] =
     [previous cap 37 + 1, cap 40], inside the window.
   - After FOG (8 badges, cap 42, window 41–42): wilds L41–42 (Dodrio,
     Tentacruel, Raticate, Rapidash, Kingler); Cooltrainer Megan L41.
   - League, cap per member (ADR 0012 amendment held exactly): Will 42
     (team L41–42), then **cap 44** after Will (Koga L43–44), **46** after
     Koga (Bruno L45–46), **48** after Bruno (Karen L47–48), **50** after
     Karen (Lance L49–50). The band read 43–44, 45–46 … each time, and
     `level_to_cap` matched it. Beaten-room levels showed rescaled in
     get_state's `nearby_trainers` after the cap rose (Ecruteak Gym 41–42).
   - Medium at the cap is hard with a 4–5 Pokémon team and no healing
     between league rooms: enemies sit at the cap and usually outspeed;
     crits decided several turns (Jynx 110, Xatu 75+, Exeggutor, Lance's
     Hyper Beam). The first league attempt with four Pokémon failed at
     Bruno; adding Dodrio (the only party member faster than most of
     Bruno and Lance) made it winnable. Lance and Will each needed
     Explosion/Revive/sacrifice play. Wild Medium Dodrio L42 fainted two
     of my L42 Pokémon while I tried to catch it.

6. **Bugs and friction, ranked (Segment 2)**
   1. **pace chose water over grass.** On Route 27 at (46,4), `pace
      {species: [DODRIO, DODUO]}` (grass species) walked water cells once
      Surf was usable and ran 20 Tentacruel encounters to
      `encounters_done`; it should prefer encounter cells whose table has
      the species.
   2. **`level_to_cap` declines every move by default**, including
      EARTHQUAKE (Graveler L42), CROSS CHOP (Machoke L44) and EXPLOSION
      (Graveler L48); a learn map works, but the default silently loses
      moves a player would want (no move relearner in Gen 2). Cost two
      reloads.
   3. **route_to from Kurt's House (a pocket) said only `unreachable`**
      for MORTY with no `missing` or blackout hint (the Segment 1 bug 2
      shape again).
   4. **`fight(repeat)`'s lethal_risk remembers the biggest hit ever
      seen** (a crit), so it stops a Growlithe that a normal hit wouldn't
      faint; `lethal_risk: false` was needed often in the league.
   5. **wellRocketGuard is not observable:** not in get_state, and
      `debug_exports` only writes (`{set: []}`), so `fired`/`on` could not
      be confirmed; only the flag flip shows it worked.
   6. **`travel_to` blocked by a wandering NPC** (Violet Lass at 28,30)
      returned `blocked`; calling again went on.
   7. **Catching:** 18 balls missed a Dodrio at 18–33 HP (Poké/Great/Ultra
      ×1–2 ≈ 16–28% each by the Gen 2 formula in gen1recomp's
      `battle/gen2/Catching.lua`; the mod has no catch hook). Probably just
      variance (~2%), noted in case it isn't.
   8. Dodrio's max HP read 110 after a heal, 112 after a swap_party (wild
      stats recomputed on a party move?).
