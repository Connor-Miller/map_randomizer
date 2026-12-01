# 0018 — PERMAREPEL: a REPEL that never runs out

Date: 2026-12-01 · Status: accepted

## Context

Shuffled doors send the player through a lot of grass and caves between the
places they need to be. The user asked for a key item that switches on a
repel that never ends, and chose that it work like a normal REPEL (only
wild Pokemon below the lead's level stay away) rather than blocking every
wild battle.

## Decision

- **Item.** `PERMAREPEL` ("PERMAREPEL"), registered through
  `mod.content.items` / `item_effects` like the RETURN WING (ADR 0015): Key
  Items, cannot be tossed. Every save gets one, switched off, on
  `save.created` / `save.loaded`, and never a second.
- **The switch.** Using it flips `mod.save "permarepel"` and says "PERMAREPEL
  is ON / OFF". It works from the PACK and from SELECT once registered: both
  reach the `item.use` claim. The `item_effects` record serves
  `Game2:usePartyItem` (the bridge's `use_item`) the same way.
- **The repel is the engine's own.** While on, the save's REPEL counter
  (`save.repelSteps`, the cart's wRepelEffect) is set to 250 (MAX REPEL's,
  so a converted .sav keeps a byte value) and topped up on `world.stepped`.
  That event fires before the engine counts the step, so the counter never
  reaches the step that ends it, and "REPEL's effect wore off" never shows.
  `World:repelSuppresses` (CheckRepelEffect) does the rest: a wild Pokemon
  below the first party member that is not fainted stays away, roaming
  Raikou and Entei included; one at or above that level still appears.
  Fishing, Headbutt, Rock Smash, the Bug Contest and scripted battles are
  not wild rolls a REPEL touches.
- **Off** zeroes the counter. While it is on, a bought REPEL answers that
  the one in effect is still working and is not used up (the engine's
  `repel_active`).
- **Exports:** `exports.permarepelItem = "PERMAREPEL"`,
  `exports.permarepel` (on or off), `exports.permarepelState`. The bridge's
  `use_item` reports it as used (`used = 1`, `permarepel`).

## Consequences

- **Tested headless** (`engine_qol_test`): registration, one per save,
  switched off; on from the PACK (counter 250, kept per save); 600 steps
  later it has not worn off; the engine's rule (a Lv 11 wild stays away from
  a Lv 12 lead, a Lv 12 one does not); off from SELECT with no PACK (the
  counter cleared, steps no longer refill it); other items pass through.
- **Seen in game** (Route 29, checkpoint `j12345d-01-route29-l8`, Hard, a
  Lv 8 lead): switched on, six wild battles in a row were all Lv 8 or 9,
  none of the Lv 7 rolls Hard also makes.
- The AI bridge's `grind` and `pace` meet fewer battles while it is on; it
  is off unless used.
