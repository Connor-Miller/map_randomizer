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
