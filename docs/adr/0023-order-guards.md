# 0023 — Order guards and order requirements from the script audit

Date: 2026-12-01 · Status: accepted

## Context

Kurt (ADR 0020) and PROF. ELM (ADR 0022) were one-time story steps that
shuffled doors let the player do out of vanilla's order, after which the
cart's script could never grant what the seed logic counts on. A read-only
audit of every key area and obstacle in `catalog.lua` against the pret
scripts (2026-12-01) found six more. None is reproduced in a run yet; each
was confirmed by reading the cited script.

## Decision

`mod/takeover.lua` aside, the guards live in `mod/orderguards.lua` (which
now also holds ADR 0020's `well_rocket`): each rule does what the skipped
script would have done once its state is reached, on map entry, save load
and (well_rocket) every flag change. `exports.orderGuards[id] = { fired, on }`.

1. **card_key.** The warehouse director (GoldenrodUndergroundWarehouse.asm,
   object flag EVENT_RADIO_TOWER_ROCKET_TAKEOVER) is gone for good once the
   Radio Tower boss is beaten (RadioTower5F.asm sets that flag), and 5F's
   shuffled stairs can reach the boss without the 3F shutter. Tower cleared,
   no card key: give CARD_KEY, set EVENT_RECEIVED_CARD_KEY and Dept Store
   B1F layout 1 (the director's own writes) and
   EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER (the 3F shutter open). The
   logic still wants the director (conservative).
2. **dragon_shrine_test** (a scene guard, ADR 0010). DragonShrine.asm scene
   0 starts the quiz on entry with no check on Clair; its RISINGBADGE makes
   Clair skip her battle (BlackthornGym1F.asm checks the badge first), so
   EVENT_BEAT_CLAIR and the gramps' move off the Dragon's Den door never
   happen. The quiz waits until EVENT_BEAT_CLAIR.
3. **elms_aide.** The aide reaches the Violet Pokemon Center only through
   Elm's SPECIALCALL_ASSISTANT (queued by Falkner's win), and any later
   specialphonecall overwrites the one pending slot. Falkner beaten, no
   Togepi egg, the aide still away and the call no longer pending: make the
   call's changes (engine/phone/scripts/elm.asm .assistant). The takeover
   guard now writes its call only into an empty slot.
4. **floria.** Floria stands at Sudowoodo only after Goldenrod City's map
   callback has run; Route 36 can come first. Not met yet: put her there.
5. **RADIO_CARD** (logic). The quiz woman is hidden during the takeover
   (EVENT_GOLDENROD_CITY_CIVILIANS): the key area needs no takeover, or the
   tower cleared.
6. **COPYCAT_MET** (logic). She only mentions the lost doll after the
   machine part is back (CopycatsHouse2F.asm): the key area needs
   POWER_RESTORED.

LOGIC_VERSION 2026-12-01.16.

## Consequences

- Tested: `engine_takeover_test` (each guard fires in its state and not
  otherwise; the takeover guard leaves a pending call alone), `logic_test`
  (the shrine guard holds scene 0 until Clair; RADIO_CARD and COPYCAT_MET
  requirements).
- Seeds derive different layouts again (johto 4242 -> 2654440003).
- The audit's coverage list (grants checked and judged safe) is in its
  report; the AI runs remain the check in play.

## Amendment (2026-12-01): the Radio Tower boss

The audit judged the boss safe because his scene needs the fake director's
first, but the logic did not say so: RADIO_TOWER needed only TAKEOVER. On
johto 606 the boss's cell (16,5) did nothing until the fake director at
(0,3) was beaten (RadioTower5F.asm: the coord event runs in
SCENE_RADIOTOWER5F_ROCKET_BOSS, set by FakeDirectorScript). RADIO_TOWER now
needs BASEMENT_KEY too, the fake director's grant. LOGIC_VERSION
2026-12-01.17.
