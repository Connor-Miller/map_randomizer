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

### Fixed
- Water-to-water steps were tagged SURF, splitting every water cell into its
  own region; cross-map steps now respect side-wall arms (Cinnabar's cliffs);
  the Ecruteak Gym gate no longer has a way round it.
