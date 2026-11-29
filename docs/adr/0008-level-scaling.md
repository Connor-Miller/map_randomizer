# 0008 — Level scaling by badges held

Date: 2026-11-29 · Status: accepted

## Context

Door shuffling puts late areas early. The first Johto playthrough (johto seed 12345) met Lv 26 wild Pokémon and a trainer it could not avoid, Psychic Nathan's Lv 26 Girafarig, with a Lv 6 starter. The logic stays access-only (ADR 0002, 0006): any order the doors allow must stay playable. So battles follow the player, not the map.

## Decision

- **Mod option `scaling`**: `on` (default) or `off` (vanilla levels). It is read at every battle, not stored per save. Turning it off mid-run affects only later battles. A save's layout doesn't depend on it, and the levels it changes are per battle.
- **Badges** are the 16 gym-leader `EVENT_BEAT_*` flags, read through `mod.world:getFlag` at battle time.
- **Curve** (`mod/logic/scaling.lua`, numbers we author, with their pret sources):
  - **0–8 badges**: the mean wild level of the routes a vanilla player crosses holding that many badges (data/wild/johto_grass.asm): 4, 6, 11, 15, 16, 18, 22, 25, 31.
  - **9–16 badges**: a ramp from Route 26/27 toward Route 28 and Mt. Silver (data/wild/kanto_grass.asm): 33, 35, 36, 38, 39, 41, 42, 44. Crystal's Kanto routes (Lv 2–33, all after the league) are no guide.
- **Wild encounters** (`encounter.roll`, `encounter.fishing`): the level is the curve ±2 at random. The species is fitted to the level (see below). The engine builds wild moves from the level itself.
- **Trainers** (`trainer.party`): every member shifts by the same amount, so the team keeps its internal spread and its ace lands on a target:
  - **ordinary trainers**: curve + 1;
  - **rivals**: curve + 2;
  - **gym leaders**: the nth gym fought (n = badges held + 1, the leader's own badge never counted) plays like vanilla's nth: 9, 16, 20, 25, 30, 31, 35, 40 for Johto, then Kanto's aces sorted and kept above Clair: 41, 44, 46, 47, 48, 49, 50, 58 (data/trainers/parties.asm);
  - **league**: the ace of the last gym you could have beaten (`GYM_ACES[max(k,1)]`) plus Will +2, Koga +4, Bruno +6, Karen +7, Lance +10, Red +23. With 8 badges that is exactly vanilla's 42/44/46/47/50, and with 16 Red's 81. The league is always the hardest fight for the badges held, and with few badges it stays within reach.
- **Moves**: a set that is still legal at the new level is kept. That means every move is a level-up move learned by then or one of the species' TM/HM moves. Otherwise it is rebuilt as the cart's default (the last four level-up moves at the level, as Mon.movesAtLevel does), with the old moves that are still legal folded back in over the oldest defaults. A taught TM survives. Psybeam on a Lv 5 Girafarig does not. Held items are kept.
- **Species**: fitted from the player's own evolution rows.
  - Level and stat evolutions devolve below their level and evolve once due, but only when the species has a single evolution.
  - Item, trade and happiness evolutions devolve below Lv 25 (authored) and never evolve upward.
- **HP**: full at the new level. The battle's `Mon.refreshStats` recomputes the stats.
- **Exports**: `exports.scaling = { on, curve, gymAces, league }` and `exports.levelFor[k] = { center, min, max, gymAce }` for k = 0..16, all plain data.

## Consequences

- Verified in game (johto seed 12345, 0 badges): Psychic Nathan's Girafarig came out Lv 5 (TACKLE, GROWL, CONFUSION, STOMP, 22/22 HP), and a Route 44 wild Tangela came out Lv 5.
- **Not covered**:
  - Headbutt, Rock Smash and roamer encounters: the engine doesn't route them through `encounter.roll` (mod-api-gen2-compat.md).
  - Static and scripted battles: Sudowoodo, the Red Gyarados, Lugia, Ho-Oh, Suicune, Snorlax, the Electrodes (`loadwildmon`), and Bug Contest catches. Their levels stay vanilla (amended: `loadwildmon` statics scale since ADR 0010). `trainer.party` does cover every trainer battle, including the Rocket executives.
  - Held items are kept, not scaled.

## Amendment (2026-11-29): `off` is vanilla everywhere; an optional cap

- `scaling = off` leaves every battle at its vanilla level: wild rolls, fishing, trainers and the league (`trainer.party`), and static battles (ADR 0010). That is tested headless.
- The option sits in the MODS manager, reached from the start menu's MODS row on Gen 2 (F10 is the Gen 1 shortcut). It is read live.
- ADR 0012 adds `level_cap` (default off) and the SUPER CANDY on top of scaling.
