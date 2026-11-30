# 0014 — Field moves: the HM and its badge are enough (hm_free)

## Context

ADR 0006 made a field move need the HM, its badge and a party Pokémon that
can learn the move (`HM_USER_<MOVE>`: every starter's family learns it, or a
catchable encounter of a species whose family does). In play this means
catching and teaching a learner for each obstacle, and carrying it. The
shuffle can put a Waterfall long before a learner turns up, and a driver has
to plan a catch and a teach for every HM.

## Decision

- **Option.** `hm_free`, "FIELD MOVES": "BADGE ONLY" (`on`, the default) or
  "NEEDS LEARNER" (`off`, the cart's rule and ADR 0006's).
- **In game (`mod/hmfree.lua`).** With it on, holding the HM and its badge is
  enough for CUT, FLY, SURF, STRENGTH, FLASH, WHIRLPOOL and WATERFALL.
  - **Facing the obstacle.** The engine asks CheckPartyMove
    (gen1recomp `FieldMoves.partyMoveUser`, `World:partyMoveUser`) through
    the `fieldmove.eligibility` hook for every learner-gated field move: Try*OW
    for a tree, a whirlpool, a waterfall, a shore, a boulder. When no party
    mon knows the move and the HM is in the bag, the hook answers with the
    first party mon that is not an egg. Its name goes in "<MON> used CUT!".
    The badge is still the engine's own check, after the hook.
  - **The party menu.** GetMonSubmenuItems lists only the field moves a mon
    knows, in a box that holds eight rows (it grows up from a fixed bottom,
    so a ninth would leave the screen). `ui.party.submenu` adds a row for each
    HM held with its badge that the mon does not know, before STATS, when they
    all fit with CANCEL kept. Otherwise it adds one FIELD MOVE row; choosing
    it reopens the same submenu (`PartyMenu:openSubmenu`) as a second list of
    those HMs and CANCEL (at most 7 + 1 rows). No row is dropped and CANCEL is
    always there. The engine turns a `{ move = }` row into its own field-move
    row. The menu path (`World:useFieldMove` → `FieldMoves.fromMenu`) checks
    the badge and takes the move on trust, so FLY and FLASH work from there.
    A mon whose cart menu is already full (four field moves, no CANCEL) gets
    no row; every other party mon's menu has it. The battle party menu is
    left alone.
  - **Why a second list.** First version capped the menu at eight rows and
    silently dropped WATERFALL and CANCEL with five HMs held (found live by
    the bridge worker). The engine's submenu does not scroll, and showing
    only the moves usable where the player stands would mean copying the
    engine's tile checks into the mod.
  - ROCK SMASH and HEADBUTT are TMs and keep needing a learner.
- **Logic (`logic/catch.lua`).** Under the option, `<NAME>` is the HM and the
  badge; `HM_USER_<MOVE>` is dropped from it. `HM_USER_<MOVE>` is still
  derived, for `Catch.learnerSources` and drivers. ROCK_SMASH keeps its
  learner. `Seed.world(..., { hmFree = true })`, `World.build(..., scope,
  { hmFree })`, `world.hmFree`, `Seed.summary(...).hmFree`.
- **Stored with the save, like scope.** A layout is a function of (derived
  seed, scope, hmFree), so the value is stored as `hmFree` in per-save storage
  and in `savedLayout`, and the save's value wins over the option. In-game
  behaviour follows the save's value too (`exports.hmFree`). A save from
  before this option was built needing learners, so it plays as `off`.
- **CLIs.** `tools/seed.lua` and `tools/proof.lua` default to hm_free on;
  `--needs-learner` turns it off.

## Consequences

- On seeds 1–200 the option changes no layout or pass rate: learners are
  catchable early enough that `HM_USER_*` never decided a sphere. It removes
  the catching and teaching from play and from the driver's plan.
- The bridge's route planner builds its own world (`tools/bridge/route.lua`).
  It must pass `hmFree = exports.hmFree` to `Seed.world` and stop treating
  `HM_USER_*` as "a party mon knows it" under the option, or it plans catches
  the game no longer needs.
- **Verified headless** (`tests/engine_hook_test.lua`): through the real
  `FieldMoves.partyMoveUser` and `tryCutOW`, HM01 in the bag with no learner
  gives CUT a user and the ask; no HM07 gives no WATERFALL user; Rock Smash
  still needs one; without the HIVEBADGE the engine still refuses. On the
  engine's own gen2 PartyMenu (ROM labels stubbed): two HMs go before STATS
  with CANCEL kept, FLY waits for the STORMBADGE; seven HMs give one FIELD
  MOVE row that reopens as all seven and CANCEL; the five-HM case keeps
  WATERFALL and CANCEL; CANCEL closes the list; the battle list is untouched. A save stored with hm_free off keeps needing learners whatever
  the option says. `tests/logic_test.lua` checks the requirements and that
  full 4242 is beatable and strand-free under the option.
- **Not verified in game yet:** the party-menu rows and a FLY from the menu
  through the real UI.
