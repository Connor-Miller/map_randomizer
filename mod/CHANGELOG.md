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
