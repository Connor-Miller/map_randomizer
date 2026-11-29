# 0007 — Scope: the full game, or Johto up to the league

Date: 2026-11-29 · Status: accepted

## Decision

- **Mod option `scope`**: `"full"` (the default; goal Red, 22 completion battles, as before) or `"johto"`.
- **`johto` goal**: Champion Lance, `EVENT_BEAT_CHAMPION_LANCE` (set in LancesRoom.asm). The logic's goal is the `ELITE_FOUR` key area, because the league is one key area at Will's room and the chain behind it stays vanilla.
- **Out of scope in `johto`**: Kanto and everything after the Elite Four. That includes Route 28, Mt. Silver (Silver Cave), the S.S. Aqua's other end, the Magnet Train's other end, and the Route 22 side of the Victory Road Gate. Out-of-scope maps come from each map's own `landmark` (the cart's Pokégear landmark ids, constants/landmark_constants.asm), not a hand list:
  - **Kanto**: `KANTO_LANDMARK` ($2F) to `KANTO_LANDMARK_LAST` ($5E). The cart files part of the league path under Kanto, so these stay in scope: Victory Road $58, Route 23 $59, Indigo Plateau $5A (the Elite Four rooms too), Route 26 $5B (and the Victory Road Gate), Route 27 $5C and Tohjo Falls $5D.
  - **Post-league**: Silver Cave $2E and the Fast Ship $5F. Route 28 ($5E) is already in the Kanto range.
  - Result: 156 maps out of scope.
- **What "out" means**:
  - No key area or optional source (mart, rod, encounter) on those maps counts or grants anything.
  - Every door on or into them is fixed (`out_of_scope`), so no Johto door can lead there.
  - Every fixed edge into them (the Victory Road Gate's Route 22 and Route 28 doors, the S.S. Aqua, the Magnet Train) needs `OUT_OF_SCOPE`, which is never granted.
  - Post-league key areas on in-scope maps are named: Elm's S.S. Ticket.
- **The pool**: 468 doors (234 pairs) instead of 758.
- **Seeds**: a layout is a function of (derived seed, scope). The derivation formula is unchanged, and the scope changes the world the shuffle runs on, so the same input seed generally gives different layouts per scope. `full` layouts are byte-for-byte what they were. `exports.scope` names the scope.
- **Per save**: the first time a save needs a layout, the seed (a fresh random one for option 0) and the scope are taken from the options and stored in the save together (`mod.save` `inputSeed`, `scope`). After that, the stored pair wins over the options. A save that stored only a seed (before scopes) is `full`.
- **Completion**: `johto` covers 13 battles: the 8 Johto leaders, the four Elite Four members and Lance. `Completion.list(scope)`, `evaluate(getFlag, scope)`, `flags(scope)` and `spheres(result, scope)` all default to `full`, and `Completion.items` stays the full list. The GOALS row shows the save's scope.

## Consequences

- Johto vanilla calibration: 18 spheres, 41/41 key areas, Lance in sphere 14, 0 strandings. On 200 seeds, 38.5% pass at about 33 ms per attempt.
- **Behaviour change**: a non-zero seed option no longer overrides a save that already stored a seed. Before this, it did. To replay with another seed or scope, start a new game.

## Amendment (2026-11-29): the layout is stored in the save

A catalog fix (the Ruins chambers, ADR 0009) changed the layout johto seed 12345 derives. A save that stores only its seed would be reshuffled by a mod update.

- **First build:** the first time a save needs a layout, the mod stores `savedLayout = { seed, derived, scope, logicVersion, layout }` in its per-save storage. `layout` holds one direction per pair, at most 375 entries; the engine's `SaveSerializer` round-trips it in about 22 KB.
- **Later loads** use it as-is, whatever the options or the build (`Seed.LOGIC_VERSION` only records which build made it). The hook routes by the stored pairing, even for a door this build would keep fixed.
- **Fallback:** if any stored id is not a door on this cart, the mod says so in `exports.status` / `exports.layoutWarning` and rebuilds from the stored seed and scope.
- **Old saves** that stored only a seed and scope are rebuilt once from those, and their layout is then stored.
- `exports.layoutSource` is `"save"` or `"built"`.
- **Consequence:** a playthrough keeps the layout it started with, including any logic bug a later build fixes. Starting a new game picks up the fix.

## Amendment (2026-11-29): re-read on every save load

- **The bug:** the mod cached the layout it built at boot, keyed by seed and scope. After CONTINUE (or a bridge checkpoint) the engine points `mod.save` at the loaded save's `modData` (`Game2:adoptSave`), but the cache key often matched. So the loaded save's stored layout was ignored until a reboot, and `exports.layoutSource` stayed `"built"`. After a mod update that changes layouts, a loaded playthrough would have been routed by the new build's layout.
- **The fix:** on `save.loaded` (CONTINUE, emitted by `Game2:continueGame` after the adopt) and `save.created` (NEW GAME), the mod drops its cached layout and safe Centers and builds again from the save. That means the stored layout (`"save"`), or a fresh one stored at once in a new save.
- The bridge's checkpoint load already calls `Game2:continueGame`, the same path, so it needs no change. In game, `checkpoint_load j12345d-33` now reports `layout_source: "save"` with the save's own `logic_version` 2026-11-29.5.
