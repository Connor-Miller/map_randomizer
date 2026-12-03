# Changelog

## [0.2.9] - 2026-12-02

### Changed
- No longer marked experimental: five more AI playthroughs of Johto
  finished on every difficulty, and human play has gone well. The mod
  manager now enables it by default once installed.
- Not compatible with Gen1WildUI; don't run the two together. This mod
  works around its PACK and POKEMON BOX crashes, but its PARTY menu still
  crashes on current engine versions.

## [0.2.8] - 2026-12-01

### Fixed
- The Rocket takeover warning in a gym is no longer skipped when the gym
  itself is a dead end; it still only shows when winning would cut you off
  further.

## [0.2.7] - 2026-12-01

### Fixed
- The seed logic now knows the Radio Tower boss only appears after the
  fake director on 5F is beaten (ADR 0023 amendment). Seeds build new
  layouts (logic 2026-12-01.17).

## [0.2.6] - 2026-12-01

### Fixed
Story steps that shuffled doors can put out of order (ADR 0023, from an
audit of the game's scripts):
- Beating the Radio Tower boss before meeting the director in the
  Underground warehouse no longer loses the CARD KEY.
- The Dragon Shrine's quiz waits until Clair is beaten; taking it first
  made Clair skip her battle and kept the Dragon's Den door blocked.
- Elm's aide comes to the Violet Pokemon Center even when another phone
  call replaced Elm's.
- Floria waits at Sudowoodo even if Route 36 comes before Goldenrod City.
- The seed logic no longer expects the RADIO CARD during the takeover or
  the Copycat's lost-doll hint before the power is back. Seeds build new
  layouts (logic 2026-12-01.16).

## [0.2.5] - 2026-12-01

### Fixed
- PROF. ELM now takes the MYSTERY EGG after the ZEPHYRBADGE too. Beating
  Falkner first (possible with shuffled doors) made him refuse it for good,
  which kept Route 30's battle demo in the way of Route 31 (ADR 0022).

## [0.2.4] - 2026-12-01

### Fixed
- The seed logic no longer counts a Strength boulder as passable from a
  side where it jams against a wall (Whirl Island B1F's, from the north;
  ADR 0021).
- Entering the Elite Four before the 8th badge: once Will is beaten the
  level cap follows the next member instead of staying at the 8th gym's
  (ADR 0012 amendment). Seeds build new layouts (logic 2026-12-01.15).

## [0.2.3] - 2026-12-01

### Fixed
- Clearing Slowpoke Well before talking to Kurt (possible with shuffled
  doors) left the Azalea Rocket in front of his door for good, which could
  block the Burned Tower, Morty, SURF and the League. The mod now sends him
  off once the well is cleared, and a save already stuck repairs itself on
  load (ADR 0020). Seeds build new layouts (logic 2026-12-01.14).

## [0.2.2] - 2026-12-01

### Removed
- The "NO WAY BACK FROM HERE ON FOOT" box (ADR 0015 amendment). The
  Rocket takeover warning in a gym stays.

### Fixed
- With FIELD MOVES: BADGE ONLY, a save that stores Johto badges by
  position read the STORMBADGE and MINERALBADGE swapped, so the party menu
  could offer FLY for the wrong badge. It now reads them in the engine's
  order.

### Tests
- Level scaling counts badges in any order (Pryce's alone is one; a Kanto
  gym counts too), through the real hooks.
- The logic's field-move badges match the engine's checks, and on sample
  seeds no water is reachable without SURF (the HM without the FOGBADGE
  never opens it).

## [0.2.1] - 2026-12-01

### Changed
- Level caps stretched so no two required fights in a row are one level
  apart, on every difficulty (ADR 0019): the 6th gym 31 -> 34, the 7th
  35 -> 37, Karen 47 -> 48, and the Kanto gyms 42-54 in steps of two (after
  the league the caps run 50, 52 ... 64, then Red 81). Medium at 5 badges
  is now 31-34 instead of everything at 31.

## [0.2.0] - 2026-12-01

### Added
- DIFFICULTY option: EASY (default, as before), MEDIUM and HARD (ADR 0017).
  Medium keeps every enemy Pokemon above the previous level cap; Hard keeps
  them within 2 of the cap, and gym leaders, the Elite Four, Lance, Red and
  the rival field 4-6 Pokemon.
- PERMAREPEL key item: switches a REPEL that never runs out on or off
  (ADR 0018).

### Changed
- Level scaling never devolves: a scaled-down Pokemon keeps its species.

## [0.1.3] - 2026-11-30

### Fixed
- A box that still has its default name no longer crashes the game when
  another mod's box screen asks for the name without the game's text
  (Gen1WildUI's POKEMON BOX on gen1recomp 0.4.6+). It reads BOX<n>
  (`boxname.lua`). Seen on Android when opening Bill's PC.

## [0.1.2] - 2026-11-30

### Changed
- First public release (MIT). Marked experimental while human testing
  settles. The manifest now declares `engine_internals`, since
  `packlabel.lua` patches the engine's PackMenu.

## [0.1.1] - 2026-11-30 (v0.1.1-test2)

### Fixed
- A PACK item menu row the game has no label for (Gen1WildUI's Modern Bag
  adds PIN / UNPIN) no longer crashes the game; it shows under its own name
  (`packlabel.lua`). Seen on Android when opening the Super Candy's menu.

## [0.1.0] - 2026-11-30 (v0.1.0-test1)

### Added
- Scaffold: manifest (api 3, gen2) and a pass-through `warp.destination` hook.
- Seed logic in `logic/`: doors, regions, the Crystal requirements catalog, a
  logic-aware two-way door shuffle, the sphere sweep and `beatable(seed)`.
- `seed` option (0 = random, kept per save); the hook routes each pairable door
  to its partner's arrival tile. `exports` publish the seed, the layout and a
  summary for the AI bridge.
- Crystal only: on Gold or Silver the mod leaves every warp vanilla.
- Field moves need a Pokémon that can learn them (a starter family or a
  catchable encounter, from the player's own data); Poké Balls come from Elm's
  aide or a ball mart (ADR 0006).
- Seeds that could strand the player are rejected (`logic/strand.lua`);
  pocket rooms, script and forced moves are modelled; vanilla strands 0.
- Completion: `logic/completion.lua` (22 goals), `exports.completion`, and a
  GOALS start-menu row that shows progress in the message window.

- `scope` option: `full` (default) or `johto` (goal Champion Lance; Kanto and
  post-league areas stay vanilla and out of the pool). The seed and scope are
  stored per save, so changing the options never reshuffles an existing save;
  `exports.scope`; the GOALS row follows the scope (ADR 0007).

- Level scaling (`scaling` option, on by default): wild, fishing and trainer
  levels follow the badges held; gym leaders play like vanilla's nth gym, the
  league sits above the last gym's ace; illegal moves are rebuilt from the
  learnset and species are fitted to the level; `exports.scaling`,
  `exports.levelFor` (ADR 0008).

- Whiteouts land inside the last Pokémon Center entered, or at home before
  any; the anti-strand rule's blackout escape relies on it (ADR 0009).
- Manual steps: the four Unown puzzles and the Goldenrod switches are named
  (`manual = true`); `logic/manual.lua` answers which ones a route crosses.
- `Scaling.preview` / `Scaling.wildBand` for drivers (no RNG).

- Static battles scale too (`script.command` on `loadwildmon`). The species
  is kept. Legendaries take the next gym's ace (Suicune at 0 badges is Lv 9,
  at 7 badges vanilla's 40), and other statics take the curve + 4.
  `catalog.staticBattles`, `logic/forced.lua` (`forMap`) and
  `Scaling.preview("static", ...)` / `Scaling.staticLevel` are there for
  drivers (ADR 0010).
- `level_cap` option (default off; ADR 0012). EXP stops at the next required
  opponent's scaled ace (`Scaling.levelCap`), and a Rare Candy refuses there.
  `exports.levelCap`, `levelCapOn` and `levelCapItem` are published.
- SUPER CANDY: a reusable key item in every scaling save. It raises the party
  to the cap (or the next opponent's ace) one level at a time, through the
  game's own move-learning and evolution.
- `Catch.learnerSources(world, move, result?)`: the encounter tables
  (species, map, method, sphere) the logic counts as HM users, for
  "where do I catch a Waterfall user".
- `Manual.boulders`: the Strength boulder puzzles as data (hole puzzles with
  each boulder's hole and done flag; path boulders), with push-order notes.
- `Manual.solved` (the switch puzzle's shutter flags, the Unown puzzles'
  solved flags), the switch sequence as data, and `Manual.talkBlockers`
  (Eusine in Burned Tower B1F).
- Scene guards: Tin Tower 1F's forced Suicune waits for the Clear Bell, and
  Radio Tower 5F's fake director waits for the takeover (ADR 0010).
- A save stores its layout (seed, scope, logic version, door pairs) the first
  time it needs one and keeps it across mod updates and option changes;
  `exports.layoutSource` (`save` / `built`), `exports.logicVersion` (ADR 0007).

- NPC markers (`npc_markers` option, on by default): a small bubble over every
  object on the map that still has something for the player: red `!` for
  unbeaten trainers and static battles, amber `!` for a story NPC at a key
  area, blue for a pending trade, green `+` for a gift, a yellow diamond for
  an item ball. Classified at runtime from the object's own script
  (`logic/interest.lua`), cleared once done; `exports.markers` lists the
  current map's (ADR 0013).
- `hm_free` option, FIELD MOVES: BADGE ONLY (default) / NEEDS LEARNER. With
  it on, the HM and its badge are enough for CUT, FLY, SURF, STRENGTH, FLASH,
  WHIRLPOOL and WATERFALL, facing the obstacle (`fieldmove.eligibility`) or
  from any mon's party menu (`ui.party.submenu`: rows before STATS when they
  fit the cart's eight, else one FIELD MOVE row that opens them as a second
  list with CANCEL); the logic drops
  `HM_USER_<MOVE>` for them. Stored per save and in `savedLayout`, like the
  scope; `exports.hmFree`; `tools/seed.lua --needs-learner` (ADR 0014).
- An older build's stored layout is re-checked under today's logic:
  `exports.layoutCheck`, and `exports.layoutWarning` plus a GOALS page when
  it can strand (ADR 0007 amendment).

- RETURN WING: a key item in every save, used from the PACK. It is the
  engine's Teleport to the next whiteout's landing (the last safe Center, on
  its exit mat). It doesn't heal, isn't used up, and works indoors too. It
  refuses, saying why, in battle, during a scene, before any safe Center, at
  that Center already, in the league's rooms, the Battle Tower or the Fast
  Ship, and during the Bug-Catching Contest. `exports.returnItem` (ADR 0015).
- Dead-end hint: a box along the bottom of the screen where no way leads back
  on foot ("RETURN WING or lose a battle → <area>"). In a gym whose win would
  start the Rocket takeover and cut the player off, it warns before the
  battle. `exports.deadEnd` (ADR 0015).
- Door log: every shuffled door taken is kept per save. GOALS now opens a
  screen with a GOALS page and a DOORS page (found/total, grouped by area,
  each pair listed from both sides, scrollable). `exports.doorLog`
  (ADR 0015).
- Level cap on screen: LEVEL CAP and CAP marks on the party screen; "<MON>
  is at the level cap (nn)" instead of "gained 0 EXP" (ADR 0012 amendment).
- NPC markers: gifts and battles started by a scene or coord event (the
  Burned Tower rival, the Route 32 Miracle Seed, Mr. Pokémon's egg) are
  marked over the NPC the scene uses, or on the trigger cell. Bubbles at the
  top edge go beside the head, and markers follow the TILT projection
  (ADR 0013 amendment).

### Changed
- Pass rates: the shuffle keeps its frontier open (while 3 or fewer open
  doors are usable, the next island must offer another usable door or a new
  grant), and trap doors stay vanilla: the Lighthouse, Rocket Base and Tin
  Tower keep their own stairs (`catalog.fixedGroups`), plus Route 27's falls
  door, five Goldenrod takeover pockets, the Underground's locked door and
  two Ruins ledge pockets. Seeds 1–200: johto 4.1% → 39.5%, full 4.4% →
  52.5%; a seed takes 0.15–0.23 s after the world is built. Layouts for a
  given seed differ from earlier builds. `LOGIC_VERSION` 2026-11-29.11
  (ADR 0006 amendment).
- With LEVEL CAP on, a mon taken back from the Day Care above the cap comes
  back at the cap: experience and stats for that level, full HP, its moves
  kept (ADR 0012).
- SUPER CANDY works only with LEVEL CAP on. With the cap off it does nothing
  and says "Turn on LEVEL CAP to use it" (it used to aim at the next
  opponent's ace).
- Object gates from `tools/audit.lua --groups`: Route 30's battle demo
  (until the egg), Azalea's second Rocket (until the well), Blackthorn's gramps
  (Dragon's Den, until Clair) and super nerd (gym, until the Radio Tower),
  Mahogany's gym pokefan (until the hideout), the Route 5/6 Underground Path
  pokefans (until the power), the first Wise Trio (until the Clear Bell).
- The Ruins of Alph chambers' pits open only after their Unown puzzle, and
  their walls stay shut (changeblock audit). The pool drops by 8 doors, so
  layouts for a given seed differ from earlier builds.
- A non-zero seed option no longer overrides a save that already stored a seed.

### Fixed
- The Radio Tower takeover starts at any 7 badges (ADR 0016). The cart runs
  it only when a takeover gym's win makes the badge count (Johto and Kanto)
  exactly 7, so with a Kanto 7th it never started and Clair was out of
  reach. `mod/takeover.lua` makes RadioTowerRocketsScript's changes when 7
  or more badges are held and it has not run (and repairs a stuck save on
  load); the logic's `TAKEOVER` is any 7 badges; the dead-end hint uses the
  same rule and reads the takeover live. `LOGIC_VERSION` 2026-11-30.13:
  johto layouts unchanged, full layouts differ (full 4242 now derives
  3668344229; 47.0% pass on seeds 1–200).
- Red counts only when he is beaten: the Hall of Fame sets
  EVENT_BEAT_ELITE_FOUR before it clears EVENT_RED_IN_MT_SILVER (set since
  the new game), and the sticky record took RED there, which removed the cap
  and stopped the Super Candy (full 4242). RED is now recorded only when his
  flag goes from clear to set in Silver Cave Room 3; an older build's RED
  record the flags contradict is dropped on load (ADR 0006 amendment).
- `Completion.evaluate` reads a record given as a list of ids too, so the
  bridge's progress keeps the league after an Indigo Plateau heal.
- Big objects block their 2x2 footprint (`catalog.bigMovements`,
  WillObjectIntersectBigObject): Vermilion's Snorlax gates (34,8)-(35,9),
  not only (34,8). Full 4242 had shipped a one-way pocket through (35,9)
  (Lavender, Routes 11-15, Violet Gym, the Route 32 Center) with "0
  strandings". `LOGIC_VERSION` 2026-11-29.12; layouts differ from .11
  (full 4242 still derives 4242, with 183 of 336 pairs changed).
- The rival fields the team for your badges (ADR 0008 amendment): below an
  encounter's vanilla badges he brings the earlier encounter's members, so
  a Mt. Moon rival at 0 badges is the counter-starter alone. A scaled
  Gastly there was immune to everything Totodile and Cyndaquil knew, and
  the scene re-arms on a loss (full 4242).
- A map edit from an earlier session no longer survives CONTINUE, a
  checkpoint load or NEW GAME (gen1recomp#3172): on `save.loading` and
  `save.created` the mod writes the cart's own blocks and object cells back
  into the shared map tables (`mod/pristine.lua`, `exports.restoredMaps`),
  so opened shutters close and Elm stands at his own cell until the loaded
  save's flags say otherwise.
- A stored pairing of a door this build keeps vanilla is applied in the
  logic too (`Logic.adjacency`), as the warp hook already did.
- Markers: story NPCs are matched to key areas by their home cells. Elm's
  intro moves his object row, which had handed ELM_EGG to the Cyndaquil ball
  (`story` instead of `gift`).
- Anti-strand: regions proven safe only by "every way in leads back out"
  are no longer targets for other regions (that was circular). A one-way
  drop into a pocket whose only other room walks back into it is now a
  stranding, as in johto 4242's Blackthorn Gym 1F with the Dance Theater
  (ADR 0006 amendment). Blackthorn Gym's stairs stay vanilla, so 2F's holes
  drop into pockets whose way out is the stairs back up. `LOGIC_VERSION`
  2026-11-29.10.
- Ice Path and Blackthorn boulder key areas are manual steps (`manual`,
  `label`, `solved` = the boulder's fallen flag), so a driver stops for them
  instead of counting them done.
- The logic reads a pristine copy of the map blocks taken at mods.loaded.
  The engine's changeblock edits the shared map tables, and a CONTINUE,
  checkpoint load or QUIT in the same session drops the undo log, so a
  layout built later in a session could see opened shutters or walls (with
  the Underground shutters open, seed 12345 pairs about 700 doors
  differently).
- Wise Trio's room: walking out east needs the Clear Bell. The (7,4) coord
  event pushes you back until Koji, and a sage stands on (7,5). Arriving on
  (7,4) through the door still lets you step straight out (obstacles take
  `pass = "out"`: only the walk onto the cell is gated). Johto 4242 was
  unbeatable through this exit. `LOGIC_VERSION` 2026-11-29.9.
- The Goldenrod switch room's EMERGENCY switch (20,11) is modelled as a
  second manual step on the warehouse side (`UG_EMERGENCY_SWITCH`, grants
  `UG_SWITCHES`, with its own `sequence` and `solved`).
- Gym leaders keep a marker until their TM is given (Whitney while she cries,
  Clair until the Dragon's Den), not only until the battle.
- `tools/audit.lua --door-coords`: coord events on or beside warp tiles that
  move the player.
- Sticky completion is seeded from a save's flags at once. It is recorded on
  every map entry and when GOALS opens, and flag reads no longer fail before
  the world stands.
- People who always stand on a cell (a standing movement and no event flag)
  are walls in the logic. The Route 32 Cooltrainer (19,8) no longer gives a
  way round the Togepi-egg coord event. `LOGIC_VERSION` 2026-11-29.7.
- That gate is one-way: the scene pushes you two steps up, toward Violet, so
  heading north past him never needs the egg (catalog obstacles take a
  `pass` direction). `LOGIC_VERSION` 2026-11-29.8.
- Completion is sticky. Each item beaten goes into a per-save record
  (`exports.completed`), so the Elite Four and Lance stay counted after Indigo
  Plateau's Center clears their flags for a rematch.
  `Completion.evaluate(getFlag, scope, stored)` merges the record, and the
  GOALS row uses it (ADR 0006 amendment).
- Ice is modelled as slides between stop cells, and a slide into a warp tile
  fires it. Ice Path B2F's boulders stop slides only once pushed down from B1F
  (they were Strength boulders standing there from the start), and Blackthorn
  Gym's 1F bridges need their own 2F boulder pushed. `logic/ice.lua` gives
  drivers moves and press routes. `LOGIC_VERSION` 2026-11-29.6 (ADR 0011).
- A loaded save (CONTINUE, a bridge checkpoint) uses its own stored layout at
  once; the layout cached at boot used to win until a restart. A new game
  stores its layout immediately (ADR 0007 amendment).
- Script hops (`kind = "script"` edges) carry `at` / `land` cells: the
  Indigo teleporter starts at the Teleport Guy (1,9).
- Whiteouts land only in a **safe** Pokémon Center: one the proof shows walks
  home without blacking out. Healing at a Center in an area cut off behind a
  one-way step no longer moves the landing there, which on johto 12345 could
  strand the player away from Kurt. `exports.safeCenters` and
  `exports.unsafeCenter` are published. The shared Pokémon Center 2F no
  longer counts as a Center (ADR 0009 amendment).
- Route 43 Gate's Rocket toll no longer walks the player off the map when a
  shuffled door brings them in at the bottom facing down (`catalog.sceneFixes`).
- The logic no longer counts the Rainbow Wing as a Tin Tower 1F reward (it
  needs the Elite Four and all three beasts), so the Tin Tower stairs stay
  closed; `LOGIC_VERSION` 2026-11-29.5 (ADR 0010).
- `logic/scaling.lua` defined `Scaling.preview` and `wildBand` six times, some
  inside other functions' bodies; one definition each now, and a test fails on
  any duplicate `function M.name` in `mod/logic`.
- Water-to-water steps were tagged SURF, splitting every water cell into its
  own region; cross-map steps now respect side-wall arms (Cinnabar's cliffs);
  the Ecruteak Gym gate no longer has a way round it.
