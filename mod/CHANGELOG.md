# Changelog

## [0.1.0] - unreleased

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

### Changed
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
