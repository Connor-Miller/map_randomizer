# Johto playthrough, seed 101 (hm_free, easy)

A frozen end-to-end run to check that an accepted seed can be finished, and
in particular that the logic never expects you to cross water or use an HM
field move before you hold that HM's badge (Surf/FOG, Whirlpool/GLACIER,
Waterfall/RISING, Cut/HIVE, Strength/PLAIN, Fly/STORM).

- **Scope** `johto` (goal Champion Lance, 13 battles in any order).
- **Seed** input 101, derived 101 (attempt 1); 8 spheres, 0 strandings,
  `logic_version` 2026-11-30.13. Spoiler: `luajit tools/seed.lua 101 --scope johto`.
- **Options** LEVEL SCALING on, LEVEL CAP on, FIELD MOVES badge only
  (`hm_free`), DIFFICULTY easy, NPC MARKERS on. Bag at start: PERMAREPEL,
  RETURN_WING, SUPER_RARE_CANDY.
- **Launch** identity `crystal-run1`, port 8771, background.
- **Frozen at** 96b7914 (mod and tools; nothing edited but this log).
- **Rules** no `debug_teleport`, `debug_party`, `debug_give` or `debug_map`;
  no data or flag edits. Checkpoints are named `j101-<nn>-<label>`.

## Segment 1 (seed 101, new game, frozen at 96b7914)

1. **Result: 13/13, Champion Lance beaten** (`get_progress` complete). Hall of Fame save `j101-40-champion`. Launch confirmed seed 101, `logic_version` 2026-11-30.13, `hm_free` true, cap on at 9, SUPER_RARE_CANDY, RETURN_WING and PERMAREPEL in the bag. One restart of the new game (Totodile could not pass sphere 0; details below).
   - **Badges in order:** Plain (Whitney), Glacier (Pryce), Zephyr (Falkner), Storm (Chuck), Fog (Morty), Rising (Clair + shrine), Hive (Bugsy), Mineral (Jasmine).
   - **League:** Will, Koga, Bruno, Karen, Lance, on the second attempt (`j101-35-league2-start` … `j101-39-l2-beat-karen`). The first attempt (7 badges, cap 40) lost to Lance; see friction 1.
   - **HM / badge gating held everywhere.** I was never asked to cross water without FOG or to use an HM before its badge. Details under "HM and badge findings".
   - **Deliberate blackouts: 1** (WHIRL_ISLAND_NW, leaving the Blackthorn/Azalea/Cianwood pocket before I had Fly). **Unplanned losses:** Sage Chow ×2 (Totodile, reloaded/restarted), Falkner ×2, Pryce ×2, Clair ×1, Lance ×1, all reloaded. **RETURN WING ×2** (Olivine Lighthouse 6F pocket, twice). Fly by hand ×4.
2. **Party at the end** (all L50, the cap):
   - Machoke: Low Kick, Seismic Toss, Vital Throw, Cross Chop.
   - Kadabra: Recover, Confusion, Disable, Psybeam.
   - Dewgong: Ice Beam, Surf, Aurora Beam, Rest.
   - Graveler: Tackle, Earthquake, Rock Throw, Magnitude.
   - Typhlosion: Flame Wheel, Quick Attack, Smokescreen, Ember.

   **Resume from `j101-40-champion`** (post-game New Bark). Game stopped gracefully; no `love` process on 8771 (the one left belongs to the run on 8772).
3. **Calls ≈ 640:** battle ~265 (fight/switch/in-battle items), travel ~130 (travel_to ~70, route_to ~45, heal/walk/take_warp ~15), dialogue/menus ~75 (advance_dialogue, talk_to, press incl. 4 manual Flys ~25), checkpoints ~55, services ~55 (level_to_cap 14, buy 12, use_item outside battle ~25, teach 1, return_home 2, black_out 1), state/progress/screenshots ~30, puzzles 8, shell 16, launch/stop 4, ToolSearch 2.
4. **HM and badge findings** (the point of this run)
   - **Water/Surf:** HM03 in the bag from `j101-13` with no FOG. `route_to(MORTY)` and others never planned water; `help` said "SURF: needs the FOG badge". The party submenu showed no SURF row until FOG (`FLY, STRENGTH, …` → `FLY, SURF, STRENGTH, …`). After FOG, `travel_to` surfed Route 41, Whirl Islands and Route 27 under hm_free with no learner. Dewgong learned Surf later only for battle.
   - **Strength** (PLAIN): Cianwood Gym, Blackthorn Gym 2F (18 pushes) and Union Cave B1F boulders were pushed by Pokémon that don't know Strength ("KADABRA used STRENGTH!").
   - **Fly** (STORM): works through the FIELD MOVE row with no learner. Refused in a cave ("Can't use that here."). With 4 usable HMs the submenu collapses to one FIELD MOVE row (as documented).
   - **Waterfall** (RISING) and **Whirlpool** (GLACIER) were never needed by any route I took. **Cut/HIVE** never came up (no Ilex route needed).
   - **No place where the only way on needed an HM or badge I lacked.** Every "missing" list matched the HMs/badges really missing.
   - **One logic gap in the HM area** (Strength): WHIRL_ISLAND_B1F's boulder can't be passed from the side the planner sends you; see bug 1.
   - **dead_end.stuck true:** (a) ELMS_LAB before the starter ("no way back on foot", noise); (b) GOLDENROD_GYM after Whitney, correct: the exit led into the Blackthorn pocket. Left by walking on and a later blackout. Never stuck in the sense of a softlock.

Running notes:

- **Restart 1 (Totodile):** chose Totodile and candied it to L9 (Scratch, Leer, Rage). Every route out of sphere 0 goes through SPROUT_TOWER_1F (3,1), in Sage Chow's sight (3×Bellsprout L5, Vine Whip ~11 SE). `route_to(GOLDENROD_CITY, avoid SPROUT_TOWER_1F)` needs STRENGTH+SURF. I lost twice at 5–9 HP. Stopped and relaunched a new game (same seed) and took Cyndaquil, which won easily (Vine Whip resisted, 2 dmg).
- **Starter** Cyndaquil, candied to L9 (`j101-01-starter`).
- **Falkner at cap 9:** lost twice (`j101-02-falkner-gym`, `j101-03-falkner-retry`, both reloaded). Pidgey and Pidgeotto spam Mud-Slap, so Tackle misses, and Tackle does only 4 to Pidgeotto. Geodude (Union Cave B1F) takes Mud-Slap SE.
- **Pryce at cap 9:** lost twice (`j101-04-pryce-gym`, `j101-05-pryce-machop`, reloaded). His party is Seel L7, Dewgong L7 (Headbutt, Icy Wind, Aurora Beam, Rest: vanilla moves at a low level) and Piloswine L9 (Blizzard, Endure) with a Hyper Potion. Machop (Mt Mortar 1F outside, (33,13) region) took Seel and Dewgong, but Blizzard did 25.
- **Whitney (Plain)** (`j101-06-whitney-gym`, `j101-07-plainbadge`): Machop's Low Kick swept Clefairy and Miltank first try. The badge needed one step off and a second talk (the Lass scene). Cap 9→16. Super Candy: Karate Chop, Rock Throw + Magnitude, Ember, Quilava.
- **Pryce (Glacier)** at cap 16 (`j101-08-pryce-gym`, `j101-09-glacierbadge`): Machop's Karate Chop on Seel and Dewgong, then Quilava's Ember on Piloswine (he used a Hyper Potion). Cap 16→20. The win was not the 7th badge, so no takeover; dead_end.warning was null.
- **HM07 Waterfall** (ICE_PATH_1F (31,7), 2 hops) and **HM04 Strength** (OLIVINE_CAFE (4,3)) picked up inside the Blackthorn/Azalea/Cianwood pocket (`j101-10-hm-strength`). On the way, AZALEA_TOWN (21,8) GRAMPS blocked `travel_to` (`blocked`, hint `talk_to`; `talk_to` gave `nothing_there`). A second `travel_to` passed (a walking NPC).
- **Deliberate blackout #1:** `route_to(FALKNER)` gave `hint blackout_only`, `blackout_map` WHIRL_ISLAND_NW. `black_out` took 1 call and landed home.
- **Falkner (Zephyr)** at cap 20 (`j101-11-falkner-gym`, `j101-12-zephyrbadge`): Ember, then Graveler's Rock Throw. Cap 20→25.
- **HM03 Surf** (`j101-13-hm-surf`): beat the five Kimono Girls (L16). Espeon's Confusion did 48 to Machop. Afterwards `route_to(MORTY)` correctly left SURF out (no FOG badge) and asked only for RELEASED_BEASTS.
- Caught Abra on ROUTE_34 (2nd ball; the first Abra teleported) and candied it to Kadabra L25 (Confusion, Disable, Psybeam).
- **Chuck (Storm)** (`j101-14-chuck-gym`, `j101-15-stormbadge`): `solve_puzzle(4,2)` pushed 3 boulders using hm_free STRENGTH ("GRAVELER used STRENGTH!" / "KADABRA used STRENGTH!": neither knows it). Psybeam swept 4 Blackbelts and Chuck. Cap 25→30.
- **Burned Tower rival** (Psybeam sweep) and **Beasts** (EVENT_RELEASED_THE_BEASTS true), both through the Ice Path B1F one-way (warned), into the Goldenrod Dept Store 5F / Burned Tower pocket.
- **HM02 Fly** from CIANWOOD_CITY (10,46) (`j101-16-hm-fly`). In that pocket `route_to(MORTY)` said `hint blackout_only` and never offers Fly. **Fly through hm_free worked:** the party submenu read `FLY, STRENGTH, STATS, SWITCH, MOVE, ITEM, CANCEL`, with no SURF/WATERFALL rows while FOG/RISING were missing (correct). Pokegear → GOLDENROD_CITY landed at (15,28). That saved a blackout.
- **Morty (Fog)** (`j101-17-morty-gym`, `j101-18-fogbadge`): Psybeam swept the gym trainers and two Haunters. Gengar's Shadow Ball (threat 114 on Kadabra) → Graveler's Magnitude 10/9 finished it. Cap 30→34. `get_progress` 5/13.
- **Clair** at cap 34 (`j101-19-clair-gym` lost: Thunder Wave/Dragonbreath paralysed 3 of 4, then Kingdra's Surf + Hyper Beam). Bought 8 Hyper Potions, 8 Parlyz Heals and Great Balls at OLIVINE_MART (VIOLET_CITY #4). Caught Seel on WHIRL_ISLAND_B1F → Dewgong L34 (Aurora Beam). Flew to Mahogany: in a cave the FIELD MOVE Fly gave "Can't use that here." (correct), so I walked out first. Won the retry (`j101-20-clair-retry`, `j101-21-beat-clair`): Aurora Beam swept 3 Dragonairs; Kingdra fell to a free switch during its Hyper Beam recharge, then Vital Throw. Cap 34→37. Respawn moved to BLACKTHORN_POKECENTER_1F (safe Center) on that heal.
- **Rising** (`j101-22-risingbadge`): Dragon Shrine quiz via `advance_dialogue` answers; 1 call. 6 badges.
- **Bugsy (Hive)** (`j101-24-bugsy-gym`, `j101-25-hivebadge`): Flame Wheel sweep. Cap 37→40. `get_progress` 7/13. See bug 1 for the Whirl Island B1F trap on the way.
- **Route to the League:** the 7th badge (Hive) started the takeover (Elm's radio call on ROUTE_26). Taught HM Surf to Dewgong. ROUTE_26 → UNION_CAVE_B1F → INDIGO_PLATEAU_POKECENTER_1F (`j101-26-league-start`).
- **League attempt 1** (cap 40, 7 badges): Will beaten, but 2 Pokémon fainted. WILLS_ROOM's entrance is sealed after the battle, yet `route_to(nearest POKECENTER)` planned 1 hop through it, and `heal(go)` failed `no_path` (hint `return_home`). Entering the Indigo PC clears every EVENT_BEAT_ELITE_4_* flag, so I reloaded `j101-26` and bought 6 Revives, 8 Hyper Potions and 3 Full Heals at the Indigo mart (`j101-28-league-stocked`).
- **League attempt 2:** Will (`j101-29-beat-will`), Koga (`j101-30-beat-koga`), Bruno (`j101-31-beat-bruno`), Karen (`j101-32-beat-karen`). League levels 37–45 (Bruno's Machamp L43, Karen's Houndoom L45) against my cap 40. The cap does not rise per E4 win in this run (stayed 40), so the Super Candy revive trick was unavailable.
- **Lance attempt 1 lost** from `j101-32` (Gyarados L41, Dragonite L44 with Thunder, Dragonite L44 with Blizzard…). `mod/logic/scaling.lua` `Scaling.levelCap`: with fewer than 8 badges the cap is always the next gym's ace (40), whatever the league progress. So a league run before the 8th badge is fought at cap 40 against L41–45+, with no per-member cap rise and no candy revives. The logic puts ELITE_FOUR in sphere 2, so this is legal and a seed can route you there early (see friction).
- Reloaded `j101-28-league-stocked` (items kept) and did **Jasmine's errand**. Lighthouse via Victory Road (rival battle there) and the Wise Trio room (no sage battles). JASMINE_EXPLAINED. RETURN WING → Blackthorn PC, **Fly** to Cianwood. SECRETPOTION (via RADIO_TOWER_4F with takeover grunts). Back to the Lighthouse (21 hops, 1 call after trainers). AMPHY, then RETURN WING.
- **Jasmine (Mineral)** (`j101-33-jasmine-gym`, `j101-34-mineralbadge`): Flame Wheel sweep. 8/13. Cap 40→42.

- **League attempt 2** (8 badges, cap 42→44→46→48→50, rising per member): the Super Candy revived fainted Pokémon between rooms. Machoke got Cross Chop and Dewgong got **Ice Beam** at cap 44. Lance: Machoke's Seismic Toss took Gyarados L44. Graveler's Rock Throw softened Dragonite L47 (Thunder). Dewgong's Ice Beam one-shot all three Dragonites, Surf took Aerodactyl, and Typhlosion's Quick Attack finished Charizard. 13/13 (`j101-40-champion`).

## Bugs and friction, ranked

1. **Logic, Strength boulder one-directional: WHIRL_ISLAND_B1F (23,26).** Arriving via DRAGONS_DEN_1F#1 → B1F (29,9) (`j101-22-risingbadge` start, held: STRENGTH+PLAIN, FOG, RISING…), `route_to(BUGSY)` planned B1F#6 (31,29) → AZALEA_GYM "uses STRENGTH". The boulder sits in a 1-wide N–S corridor (cells (23,25)–(23,27), wall at (23,28), the corridor turns west at row 27). From the north it can only be pushed one cell into the corner (23,27) and then jams. Clearing it needs a push from the south.
   - `solve_puzzle({31,29})` and the walk's own hint `{31,30}` both said "no push sequence found from here", `unsolved [{23,26, sides_reachable 1}]`.
   - After a manual push the boulder jammed (`j101-23-whirl-boulder-jammed`), and `route_to(BUGSY)` still said 1 hop with `dead_end.stuck` false.
   - `avoid: [WHIRL_ISLAND_B1F]` gives no alternative. The same planner also sends JASMINE/ELITE_FOUR routes through B1F#5 (23,31), behind the same boulder.
   - **Workaround:** reload, then `travel_to(ROUTE_26, avoid WHIRL_ISLAND_B1F)` and enter B1F from the south (ROUTE_26#3). That worked.
   - Not a softlock, because Fly and RETURN WING exist, but the logic treats the boulder as two-way.
2. **Cap/league design trap: the Elite Four in sphere 2 vs `Scaling.levelCap`.** With k < 8 the cap stays at gym 8's ace (40), while the League fields L37–48 and Lance L41–47, and the cap never rises per member. The logic happily routes you to ELITE_FOUR with 7 badges (the run did this). Lance at cap 40 was a loss, and nothing warns about it (`route_to(ELITE_FOUR)` no warn; `level_band` shows gymAce 40). With 8 badges the cap rose per member and the Super Candy revives made it straightforward. Suggest a warn on ELITE_FOUR before 8 badges, or the league cap applying at any badge count.
3. **Sphere-0 wall for Totodile:** every route out of New Bark's region passes SPROUT_TOWER_1F's Sage Chow (3× Bellsprout L5, sight covers (3,1)–(3,4), unavoidable; `walk_to` still walks into sight). Totodile at cap 9 (Scratch/Leer/Rage) lost twice. Cyndaquil won easily. Falkner and Pryce at cap 9 were also unwinnable for Cyndaquil+Geodude (Mud-Slap spam; Pryce's L7 Dewgong/L9 Piloswine with vanilla Blizzard/Aurora Beam and a Hyper Potion). Whitney fell to a wild Machop's Low Kick. Easy difficulty still has steep cap-9 gyms when only sphere-1 gyms are open.
4. **Planner ignores Fly.** In the Burned Tower/Cianwood pocket with HM02+STORM, `route_to` said `hint blackout_only` (and 19-hop Surf routes elsewhere). Fly by hand saved a blackout each time. Manual Fly costs ~6 presses/screenshots (cursor quirks: the first presses after START are eaten while the menu fades).
5. **`heal(go)` / `route_to(nearest POKECENTER)` from WILLS_ROOM** planned 1 hop through the sealed entrance (5,17), then failed `no_path` with hint `return_home`. RETURN WING here would leave the league and the Indigo Center clears all E4 flags, so the hint is a trap inside the league.
6. **`route_to(JASMINE)` returned `ok:true` with `key_area.req_held:false`** (JASMINE_RETURNED missing) and a full route, instead of `missing`.
7. **`lethal_risk` false positives:** Dream Eater against an awake Graveler (threat 99) and "seen" hits carried over from a different Pokémon (48 from Espeon on Machoke applied to Graveler) stopped `repeat` fights. Needed `lethal_risk:false` often.
8. **AZALEA_TOWN (21,8) GRAMPS** blocked `travel_to` (`blocked`, hint `talk_to`; `talk_to` → `nothing_there`). A retry passed (walking NPC).
9. **`level_to_cap` learn table:** a mistyped key (`PSYCHIC_M`) silently declined Psychic for Kadabra ("not in the table"), which cost the Psychic move for the whole league. A warning for unknown move ids in `learn` would help.
10. **Batching battle calls in parallel is unsafe** (my error, but easy to make). Queued `switch`/`use_item` calls fired after a `fight` stopped on `lethal_risk`, which switched Kadabra to Typhlosion into a crit. Every later call returned `interrupted`/`busy` harmlessly.
11. Small things:
    - "Stun Spore … didn't affect TYPHLOSION" (engine oddity, like the earlier Thunder Wave notes).
    - Crits looked frequent, e.g. three critical Psychics in a row from Xatu/Jynx across attempts.
    - `dead_end.stuck` true in ELMS_LAB before the starter (noise).
