# 0012 — A level cap at the next required opponent, and a Super Candy

Date: 2026-11-29 · Status: accepted

## Context

- **Scaling is not a ceiling.** Level scaling (ADR 0008) fits every battle
  to the badges held, but nothing stops a team from out-levelling it: in the
  johto-12345 run, trainer EXP kept the starter about 8 levels over band.
- **The reverse problem.** A player who wants to skip grinding has to fight
  wild battles to catch up after a shuffle sends them somewhere hard.
- **The ask:** an optional cap, and a reusable item that brings the team up
  to it.

## Decision

### The cap

`Scaling.levelCap(badges, league, scope)` returns the scaled ace of the
**next required opponent** (or nil when nothing is next).

**Inputs.**
- `badges`: the badge count k.
- `league`: 0–4 is the number of Elite Four members beaten in the current
  run (their live `EVENT_BEAT_ELITE_4_*` flags, which Indigo Plateau's Center
  clears), 5 is the league done (Lance beaten at least once, sticky), and 6
  is Red beaten.

**Order.**
1. A gym while k < 8: `GYM_ACES[k + 1]`, the nth-gym ace.
2. The league until it is done: the next member, Will, Koga, Bruno, Karen,
   then Lance, at `trainerAce(member, k)`.
3. Full scope only: a gym while k < 16.
4. Full scope only: Red.

**Floor.** Once the league is done the cap never drops below Lance's ace at
k.

**Values:**

| Situation | Cap |
|---|---|
| 0 badges | 9 |
| 4 badges | 30 |
| 8 badges, league | 42 (Will), 44, 46, 47, 50 (Lance) |
| johto, after Lance | none |
| full, 8 badges after the league | 50 |
| full, 12 badges | 57 |
| full, 16 badges | 81 (Red) |

**Option.** `level_cap` defaults to **OFF**. Scaling already keeps every
fight fair, so a cap is a challenge rule (like a Nuzlocke's level rule) that
a player opts into. Turning it on by default would also stop existing saves
gaining EXP after an update. It only applies with `scaling` on.

**Enforcement.**
- `exp.gain` is the hook for every battle EXP award (gen2 `Battle:giveExperiencePass`).
  - A mon at or above the cap gets 0 ("gained 0 EXP. Points!"; no extra message).
  - A mon below it gets at most what reaches the cap's threshold.
  - A mon already above the cap keeps its level.
- A Rare Candy refuses at or above the cap (the candy is kept). The engine's
  RARE_CANDY effect is overridden through `mod.content.item_effects`: the
  cart's RareCandyEffect is ported in `logic/levelup.lua` (level + 1,
  experience to the threshold, stats, HP delta, happiness), then the engine's
  own tail runs (`Game2:afterRareCandy`, learn-move prompt and evolution)
  once the party menu closes. With the cap off it behaves as vanilla.
- **Not covered:** the Day Care's +1 EXP per step has no hook (it is applied
  when you withdraw). A mon raised there can pass the cap, and it then gains
  no more in battle.

### The Super Candy

- **Registration.** `SUPER_RARE_CANDY` ("SUPER CANDY") is a new item
  (`mod.content.items`: `pocket = "KEY_ITEM"`, untossable, so the pack offers
  USE) with an `item_effects` record (`needsTarget = false`). Gen 2 routes an
  unknown field item to `Game2:usePartyItem`, which runs the record without a
  party pick.
- **Effect.** The target is the cap, or with the cap off the next
  opponent's ace. Every party mon below it rises one level at a time. Each
  level is the Rare Candy above: the cart's level-up, then the engine's
  learn-move prompts and evolution animation. Levels are applied by party
  slot, because an evolution writes a new record into the slot.
- **Fainted mons revive (kept on purpose, 2026-11-29).** As in the cart's
  RareCandyEffect, a level-up adds the HP gain, so a fainted mon below the
  target comes back with that HP. Since the candy is never used up and the
  cap rises after each league member, it can stand in for Revives between
  rooms; the user chose to keep the original Rare Candy quirk rather than
  skip fainted mons.
- **Kept, not used up.** It reports how many mons will grow. If nothing
  applies (scaling off, nothing left to train for, or the team is already
  there), it says so and does nothing.
- **Delivery.** On `save.created` and `save.loaded`, any save with scaling on
  gets exactly one in the Key Items pocket, and is never given a second.
  Switching scaling on mid-session hands it over at the next load.
- **Exports:**
  - `exports.levelCap`: the current cap, or nil;
  - `exports.levelCapOn`: a boolean;
  - `exports.levelCapItem = "SUPER_RARE_CANDY"`.

  They refresh on map entry, flag sets, option changes and EXP awards.

## Consequences

- **Verified headless** (`tests/engine_scaling_test.lua`):
  - the cap at 0 badges is 9;
  - a mon at the cap gets 0 EXP, one below it gets EXP up to Lv 9 exactly,
    and one above it gains nothing;
  - Rare Candy refuses at the cap and works below it;
  - the Super Candy raises Lv 5 and Lv 3 to 9 with one engine tail per
    level, follows a mid-way evolution, and is not handed out a second time;
  - scaling off gives vanilla EXP and candy.
- **Seen in game** (checkpoint `j12345d-33`, 5 badges):
  - the MODS manager on the start menu lists LEVEL SCALING and LEVEL CAP,
    and LEVEL CAP switches live; the bridge then reported cap 31;
  - SUPER CANDY sat in Key Items. Used, it raised Krabby 17 → 31 with the
    STOMP and GUILLOTINE prompts and the evolution to Kingler at 28.
    Typhlosion (36) was untouched;
  - Typhlosion, at 36 over the cap of 31, beat a trainer and "gained 0 EXP.
    Points!".
