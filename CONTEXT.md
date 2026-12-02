# map_randomizer — context

A gen1recomp mod that randomizes where warps lead in the Gen 2 games (Gold, Silver, Crystal).

## Glossary

- **gen1recomp / engine**: bryanthaboi/gen1recomp, a LÖVE2D/Lua remake of the Gen 1–3 games. It decodes game data from a ROM the player supplies. We don't fork it. We run it from source and load this mod into it.
- **Mod**: this repo. It's a folder with `manifest.json` and `main.lua` that the engine loads from `mods/<id>/`. Its mod id is `map_randomizer`, and it lives in `mod/` (ADR 0004).
- **Portable API 3**: the cross-generation mod API we target (`"api": 3`). It lets one entry file run on every game it claims.
- **Warp**: a door, staircase, cave mouth or other tile that moves the player to another map. A Gen 2 warp row is `{ x, y, destMap, destWarp, destGroup?, destMapNum? }`, and `destWarp` is a warp *number* on the destination map.
- **Reroute**: changing a warp's destination at runtime through the `warp.destination` hook, rather than patching map data.
- **Door**: the pairing unit for the shuffle. It's the set of warp tiles on one map that share a destination (for example, both tiles of a mat). Doors pair two-way.
- **Region**: a set of cells within one map that can all reach each other on foot. It's a node of the logic graph. Requirements on edges (HMs, badges, key items, story flags) gate moving between regions.
- **Key area**: a region holding progression: a gym leader, an HM or key-item giver, a story event, or the goal. Every key area must be reachable in a beatable seed.
- **Sphere**: one round of the reachability sweep. Sphere N is what becomes reachable after collecting everything reachable in spheres 0 to N−1.
- **Beatable seed**: a seed whose sweep reaches every key area and the goal (Red: `EVENT_RED_IN_MT_SILVER` set after `EVENT_BEAT_ELITE_FOUR`; there is no `EVENT_BEAT_RED`), with no stranding. It's the only kind of seed the mod, the CLI or the AI layer expose.
- **Pairable door / fixed door**: a pairable door is in the shuffle. A fixed door keeps its vanilla target, and the logic counts it as a fixed edge. The reasons for fixing one are 0xff return warps and the maps that depend on them, one-way pits, script-changed tiles, and excluded maps (docs/logic.md).
- **Arrival tile**: where a door puts an arriving player: the warp tile its vanilla partner targets. The hook routes each door to its partner's arrival tile.
- **Island**: what is connected without any pairable door, ignoring requirements. The shuffle grows one world out of islands.
- **Requirements catalog**: `mod/logic/catalog.lua`, the hand-written gates (obstacles, changeblock patches, key areas, script edges) taken from pret/pokecrystal.
- **Derived seed**: the seed `beatable(seed)` settles on, the first of seed, seed+k, seed+2k... whose layout passes the sweep. It reproduces its own layout.
- **Stranding**: a region the sweep reaches from which a player could be stuck: they cannot get back to the start, whether by walking, blacking out or Fly, with the names anyone there must hold. A beatable seed has none (ADR 0006).
- **HM user**: a party Pokémon that can learn a field move: every starter's family, or a catchable encounter. With `hm_free` off a field move needs the HM, the badge and an HM user; with it on (the default) the HM and the badge are enough, and any party Pokémon uses it (ADR 0014).
- **Trap door**: a door kept vanilla because shuffling it kept making one-way pockets the strand proof rejected (`catalog.fixedDoors`, and `fixedGroups` for a dungeon's own stairs; ADR 0006 amendment).
- **Frontier**: the open doors the shuffle can still use under the state so far; while it is small the next island must keep it open (`logic/shuffle.lua`).
- **Completion**: beating all 16 gym leaders, the Elite Four, Champion Lance and Red, in any order (`johto` scope: the 8 Johto leaders, the Elite Four and Lance). It is measured (`mod/logic/completion.lua`, the GOALS start-menu row), not gated by the logic. Beaten once counts for good (sticky per save), since the league's flags reset for rematches. Red counts only from the moment he is beaten in Silver Cave (his flag is set at a new game and only cleared by the Hall of Fame).
- **Scope**: how much of the game a seed covers. `full` ends at Red. `johto` ends at Champion Lance, and in it Kanto and everything after the Elite Four stay vanilla, out of the door pool and out of the logic. A save keeps the scope it started with (ADR 0007).
- **Level scaling**: wild and trainer levels follow the badges held at the moment of the battle, not the map (option `scaling`, ADR 0008). Gym leaders play like vanilla's nth gym, where n is the badges held + 1; the league sits above the last gym's ace.
- **Difficulty**: how far enemy levels sit toward the level cap (option `difficulty`, ADR 0017). Easy is the scaling curve; Medium keeps every enemy Pokémon above the **previous cap** (the cap one step of progress back); Hard keeps them within 2 of the cap and gives **major battles** (gym leaders, the Elite Four, Lance, Red, the rival) 4-6 Pokémon. Scaled Pokémon never devolve.
- **Static battle**: a scripted wild battle (`loadwildmon`): Suicune, Sudowoodo, the Red Gyarados, Lugia, Ho-Oh, the Rocket Base Electrodes and traps. It keeps its species and scales with the badges held: a legendary to the next gym's ace, anything else to the curve + 4. A **forced** one starts without the player choosing it (ADR 0010).
- **Takeover guard**: the mod starts the Radio Tower takeover itself when 7 or more badges (Johto and Kanto) are held and the cart's gym scripts did not (they only check for exactly 7, after seven of the Johto gyms; ADR 0016).
- **Order guard**: the mod does what a one-time story script would have done when shuffled doors let the player reach its state in an order the script cannot handle: the Azalea well Rocket, the CARD KEY after the tower, Floria at Sudowoodo, Elm's aide in Violet (ADR 0020, 0023).
- **Elm egg fix**: PROF. ELM's ZEPHYRBADGE check is skipped while Mr. Pokémon's egg is still to be handed in, so the egg can be given after Falkner (ADR 0022).
- **Scene guard**: a scene or coord event the mod holds back until a flag allows it, because reaching it early through a shuffled door breaks the story (Tin Tower's Suicune until the Clear Bell, Radio Tower 5F until the takeover; ADR 0010).
- **Stop cell / ice stopper**: on ice a press slides to a stop cell: the first non-ice floor, the cell before a wall or object, or a warp it fires. An ice stopper is an object that stops slides only while it is there (Ice Path B2F's fallen boulders; ADR 0011).
- **Level cap**: the scaled ace of the next required opponent (the next gym, the next Elite Four member, Lance; in the full game also the Kanto gyms and Red). With the `level_cap` option on, no Pokémon gains EXP past it (ADR 0012). Consecutive caps are at least 2 levels apart (ADR 0019).
- **Super Candy**: the mod's reusable key item that raises the party to the level cap (only with LEVEL CAP on) through the game's own level-up flow (ADR 0012).
- **PERMAREPEL**: the mod's key item that switches on a REPEL that never runs out, the engine's own: wild Pokémon below the lead's level stay away (ADR 0018).
- **RETURN WING**: the mod's reusable key item that Teleports the player to the next whiteout's landing (the last safe Center), so leaving a dead end needs no lost battle. The seed proof doesn't count on it (ADR 0015).
- **Dead end**: where the player stands when, with what they hold now, no way leads back to the start on foot or by Fly: only a whiteout (or the RETURN WING) gets them out. Legal in a beatable seed; published for the AI bridge (`exports.deadEnd`, ADR 0015), no longer shown on screen.
- **Door log**: the shuffled doors a save has gone through, one per pair, shown on the GOALS screen's DOORS page (`exports.doorLog`, ADR 0015).
- **Wall NPC**: a person with a standing movement and no event flag. They are always there, so the logic treats their cell as a wall (the Route 32 Cooltrainer at (19,8)).
- **Big object**: an object that covers 2x2 cells from its own (top-left) cell, as the game's collision does: Vermilion's Snorlax and the bedroom's big doll (`catalog.bigMovements`).
- **Manual step**: something the logic treats as free once reached, but a driver cannot do by walking (an Unown puzzle, the Goldenrod switches). It's named in the catalog (`manual = true`) and queried with `mod/logic/manual.lua`.
- **Whiteout landing**: where a blackout puts the player. While the mod is on, that's inside the last safe respawn entered, or home before any (ADR 0009).
- **Safe respawn**: a Pokémon Center the anti-strand proof shows walks home without blacking out (`exports.safeCenters`). Healing at any other Center doesn't move the whiteout landing (ADR 0009 amendment).
- **Marker**: a small bubble the mod draws over a map object that still has something for the player: an unbeaten trainer, a static battle, a story beat at a key area, a pending in-game trade, a gift or an item ball. Kinds come from walking the object's script on the player's own data (`mod/logic/interest.lua`), and it disappears once the thing is done. It's published as `exports.markers` (option `npc_markers`, ADR 0013).
- **Bridge**: the dev-only driver that exposes the running game's state and actions over a local socket. The MCP server wraps it for AI agents.
- **Checkpoint**: a named Gen 2 save that the bridge writes and restores. It's the ordinary save file under another name (SAVE and CONTINUE), so it holds position, party, flags and the mod's state, but not a running script or battle.
- **Import**: the engine's one-time ROM decode into a private cache. Only canonical US ROMs pass the SHA-1 check.

See [docs/resources.md](docs/resources.md) and [docs/adr/](docs/adr/).
