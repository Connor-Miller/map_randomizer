-- The requirements catalog for Pokemon Crystal: hand-written names, flag
-- names and coordinates (no ROM bytes). Sources are pret/pokecrystal
-- maps/*.asm and engine/; each entry names the script it models.
--
-- Shapes (see docs/logic.md):
--   obstacles   cells blocked until `req` holds (an NPC, a coord_event push-back)
--   patches     a map script's changeblock. mode "open": the block is opened
--               by an event (the opened cells need `req`); mode "close": the
--               block is closed until an event (`req` reopens it; no req =
--               closed for good)
--   keyAreas    progression: reaching the region next to (x, y) with `req`
--               grants `grants`. `anywhere = true` means any region of the map.
--   scriptEdges travel the warp hook never sees (S.S. Aqua, Magnet Train)
--   derived     capabilities computed from what the player holds
--
-- Requirement expressions: logic/req.lua.

local JOHTO = { "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER", "RISING" }
local KANTO = { "BOULDER", "CASCADE", "THUNDER", "RAINBOW", "SOUL", "MARSH", "VOLCANO", "EARTH" }
local ALL = {}
for _, b in ipairs(JOHTO) do ALL[#ALL + 1] = b end
for _, b in ipairs(KANTO) do ALL[#ALL + 1] = b end

local C = {}

-- pokecrystal data/maps/spawn_points.asm SPAWN_HOME
C.start = { map = "PLAYERS_HOUSE_2F", x = 3, y = 3 }
C.goal = "RED"

-- Scopes (ADR 0007). "full" is the whole game, goal Red. "johto" ends at the
-- league: goal Champion Lance (the ELITE_FOUR key area, EVENT_BEAT_CHAMPION_LANCE
-- in LancesRoom.asm), and Kanto plus everything after the Elite Four is out:
-- not required, not a source, not in the shuffle pool, and no fixed edge into
-- it is usable.
--
-- Out-of-scope maps come from each map's own `landmark` (the cart's
-- pokegear landmark ids, constants/landmark_constants.asm), not a hand list:
--   Kanto     KANTO_LANDMARK ($2f) .. KANTO_LANDMARK_LAST ($5e), except the
--             league path the cart files under Kanto: VICTORY_ROAD $58,
--             ROUTE_23 $59 (outside the Indigo Plateau Pokemon Center),
--             INDIGO_PLATEAU $5a (the Elite Four rooms too), ROUTE_26 $5b (and
--             the Victory Road Gate), ROUTE_27 $5c, TOHJO_FALLS $5d
--   post-E4   SILVER_CAVE $2e, FAST_SHIP $5f (ROUTE_28 $5e is in the Kanto range)
-- Key areas on in-scope maps that only matter after the league are named.
C.scopes = {
  full = { goal = "RED" },
  johto = {
    goal = "ELITE_FOUR",
    outLandmarkRanges = { { 0x2f, 0x5e } },
    inLandmarks = { [0x58] = true, [0x59] = true, [0x5a] = true, [0x5b] = true, [0x5c] = true, [0x5d] = true },
    outLandmarks = { [0x2e] = true, [0x5f] = true },
    -- ElmsLab.asm ElmGiveTicketScript: the S.S. Ticket waits for the Hall of Fame
    outKeyAreas = { SS_TICKET = true },
  },
}
C.badges = { johto = JOHTO, kanto = KANTO }

-- Field moves need the HM (or TM), the badge (gen1recomp FieldMoves.BADGE,
-- from the CheckBadge calls in engine/events/field_moves.asm; Rock Smash has
-- none) and a party Pokemon that can learn the move. logic/catch.lua turns
-- each row into <NAME> = item + badge + HM_USER_<MOVE>, and HM_USER_<MOVE> into
-- "every starter's family learns it" or CAN_CATCH + a reachable encounter of a
-- species whose family learns it. Flash is not modelled (docs/logic.md).
C.fieldMoves = {
  CUT = { item = "HM_CUT", badge = "HIVE", move = "CUT" },
  FLY = { item = "HM_FLY", badge = "STORM", move = "FLY" },
  SURF = { item = "HM_SURF", badge = "FOG", move = "SURF" },
  STRENGTH = { item = "HM_STRENGTH", badge = "PLAIN", move = "STRENGTH" },
  WHIRLPOOL = { item = "HM_WHIRLPOOL", badge = "GLACIER", move = "WHIRLPOOL" },
  WATERFALL = { item = "HM_WATERFALL", badge = "RISING", move = "WATERFALL" },
  ROCK_SMASH = { item = "TM_ROCK_SMASH", move = "ROCK_SMASH" },
}
-- ElmsLab.asm: the three Poke Balls on the table
C.starters = { "CYNDAQUIL", "TOTODILE", "CHIKORITA" }

C.derived = {
  -- Poke Balls (the aide's gift or a mart, BALLS) and a party to battle with
  CAN_CATCH = { "BALLS", "STARTER" },
  -- the Azalea Rocket at (31,9) is gone: Kurt sent him (only before the
  -- well), or the well is cleared (the mod's guard, ADR 0020)
  WELL_ROCKET_GONE = { any = { "KURT_TALKED", "CLEARED_SLOWPOKE_WELL" } },
  -- MahoganyGymActivateRockets & co: VAR_BADGES (both badge bytes, Johto
  -- and Kanto) equal to 7 after a takeover gym's win runs
  -- RadioTowerRocketsScript; the mod's guard (mod/takeover.lua, ADR 0016)
  -- runs it whenever 7 or more are held and it has not run, so any 7
  -- badges, in any order. In the johto scope Kanto's are out of reach and
  -- this is the 7th Johto badge, as before.
  TAKEOVER = { count = ALL, n = 7 },
  -- VictoryRoadGateBadgeCheckScript: VAR_BADGES > NUM_JOHTO_BADGES - 1
  EIGHT_BADGES = { count = ALL, n = 8 },
  -- OaksLab.asm Oak: VAR_BADGES == NUM_BADGES
  ALL_BADGES = { count = ALL, n = 16 },
  -- VermilionSnorlax: special SnorlaxAwake wants the radio on the Poke Flute
  -- channel (Pokegear + Radio Card + EXPN Card)
  POKE_FLUTE = { "POKEGEAR", "RADIO_CARD", "EXPN_CARD" },
}

-- Objects read from the player's own map data.
C.objectRules = {
  SPRITE_ROCK = { id = "rock", req = "ROCK_SMASH" },        -- SmashRockScript
  -- StrengthBoulderScript, on SPRITEMOVEDATA_STRENGTH_BOULDER ($19) objects
  -- only: Ice Path B2F's fallen boulders are SPRITEMOVEDATA_STILL (see
  -- iceStoppers)
  SPRITE_BOULDER = { id = "boulder", req = "STRENGTH", movement = 0x19 },
}

-- Big objects (SPRITEMOVEDATA_BIGDOLLSYM $15, BIGDOLLASYM $20, BIGDOLL $21:
-- the BIG_OBJECT palette flag in data/sprites/map_objects.asm) cover 2x2
-- cells from their own (top-left) cell: IsNPCAtCoord hands the coordinate to
-- WillObjectIntersectBigObject (engine/overworld/npc_movement.asm), and
-- gen1recomp's NPC:covers does the same. logic/world.lua widens walls, ice
-- solids and an obstacle on the top-left cell to the whole footprint. In
-- Crystal only Vermilion's Snorlax and the bedroom's big doll use them.
C.bigMovements = { [0x15] = true, [0x20] = true, [0x21] = true }

-- Object movements that never leave their cell (constants/
-- map_object_constants.asm SPRITEMOVEDATA_*): STILL, SPINRANDOM_SLOW/FAST,
-- STANDING_DOWN/UP/LEFT/RIGHT, BIGDOLLSYM, POKEMON, SUDOWOODO, the two
-- spins and BIGDOLLASYM/BIGDOLL. A person with one of these is a wall in the
-- logic (logic/world.lua), unless an obstacle gates the cell or npcLeaves
-- lists it. Item balls (OBJECTTYPE_ITEMBALL) are not walls: picking one up
-- clears its cell.
C.standingMovements = {}
for _, m in ipairs({ 0x01, 0x03, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x15, 0x16, 0x17, 0x1e, 0x1f, 0x20, 0x21 }) do
  C.standingMovements[m] = true
end
-- People with a standing movement who leave by script (map -> { ["x,y"] = why })
C.npcLeaves = {}

-- Maps kept out of the shuffle pool (their doors stay vanilla).
C.excludedMaps = {
  -- The start stays vanilla (ADR 0005): the player's house, Elm's lab and
  -- New Bark's other houses, so the starter comes before any shuffled door.
  -- Without it a seed could drop a party-less player into trainer sight
  -- lines, which the logic does not model.
  PLAYERS_HOUSE_1F = "vanilla start", PLAYERS_HOUSE_2F = "vanilla start", ELMS_LAB = "vanilla start",
  ELMS_HOUSE = "vanilla start", PLAYERS_NEIGHBORS_HOUSE = "vanilla start",
  -- The Elite Four rooms lock the door behind you and open the next one by
  -- changeblock (WillsRoom.asm and the rest); the chain stays vanilla and the
  -- league is one key area at Will's room.
  WILLS_ROOM = "Elite Four chain", KOGAS_ROOM = "Elite Four chain",
  BRUNOS_ROOM = "Elite Four chain", KARENS_ROOM = "Elite Four chain",
  LANCES_ROOM = "Elite Four chain", HALL_OF_FAME = "Elite Four chain",
  -- Battle Tower rooms are driven by scripts (BattleTower1F.asm setmapscene)
  BATTLE_TOWER_1F = "Battle Tower scripts", BATTLE_TOWER_BATTLE_ROOM = "Battle Tower scripts",
  BATTLE_TOWER_ELEVATOR = "Battle Tower scripts", BATTLE_TOWER_HALLWAY = "Battle Tower scripts",
}

-- Doors kept vanilla by id. The Magnet Train car doors are real warps, but
-- the officer's script rides you between them; keep them as the cart has them.
C.fixedDoors = {
  ["GOLDENROD_MAGNET_TRAIN_STATION#3"] = "Magnet Train car", ["GOLDENROD_MAGNET_TRAIN_STATION#4"] = "Magnet Train car",
  ["SAFFRON_MAGNET_TRAIN_STATION#3"] = "Magnet Train car", ["SAFFRON_MAGNET_TRAIN_STATION#4"] = "Magnet Train car",
  -- Blackthorn Gym's stairs stay vanilla: 2F's three holes drop into 1F
  -- pockets closed by the boulder bridges, and each pocket's way out is its
  -- stairs back up (BlackthornGym1F.asm warps 3, 4). Shuffled, a fall
  -- before the boulders could land in a pocket with no way out (johto 4242).
  ["BLACKTHORN_GYM_1F#3"] = "gym stairs", ["BLACKTHORN_GYM_1F#4"] = "gym stairs",
  ["BLACKTHORN_GYM_2F#1"] = "gym stairs", ["BLACKTHORN_GYM_2F#2"] = "gym stairs",
  -- One-way traps the strand proof kept finding (ADR 0006, pass rates): a
  -- pocket region with one door, reached by a ledge or a conditional walk.
  -- Vanilla, each door leads somewhere that walks back.
  -- Route 27's ledge east of Tohjo Falls lands at the falls door (#2)
  ["ROUTE_27#2"] = "ledge pocket",
  -- Goldenrod's takeover blockers (not TAKEOVER | CLEARED_RADIO_TOWER) cut
  -- off the flower shop, PP house, Bill's family, Game Corner and the
  -- underground's south stairs (GoldenrodCity.asm rocket objects)
  ["GOLDENROD_CITY#4"] = "takeover pocket", ["GOLDENROD_CITY#6"] = "takeover pocket",
  ["GOLDENROD_CITY#7"] = "takeover pocket", ["GOLDENROD_CITY#10"] = "takeover pocket",
  ["GOLDENROD_CITY#14"] = "takeover pocket",
  -- the underground's locked door (BASEMENT_KEY) is one-way from the
  -- switch-room side
  ["GOLDENROD_UNDERGROUND#6"] = "basement door pocket",
  -- the Ruins' east ledges drop to the Omanyte and Aerodactyl chamber doors
  ["RUINS_OF_ALPH_OUTSIDE#3"] = "ledge pocket", ["RUINS_OF_ALPH_OUTSIDE#4"] = "ledge pocket",
}

-- Doors between two maps of one group stay vanilla (a dungeon keeps its own
-- stairs; its entrances are still shuffled). Each of these had holes, a
-- hidden staircase or a one-way floor the strand proof kept failing on:
-- Olivine Lighthouse's holes (3F-5F), the Rocket Base's B1F stairs up to
-- Mahogany Mart (open only from below), Tin Tower's one-way floors (2F-9F).
C.fixedGroups = {
  OLIVINE_LIGHTHOUSE_ = "Lighthouse holes", TEAM_ROCKET_BASE_ = "Rocket Base stairs", TIN_TOWER_ = "Tin Tower floors",
}

-- Pocket rooms: entered through a fixed door and left the same way (the
-- 0xff return warp, or a script that sends you back). They hold no key area,
-- so the logic does not enter them: no edge in, and so no way to misuse the
-- shared POKECENTER_2F as a teleport between Pokemon Centers. The S.S. Aqua's
-- voyage is the SS_AQUA script edge, not the ship's rooms.
C.pocketMaps = {
  POKECENTER_2F = true, TRADE_CENTER = true, COLOSSEUM = true, TIME_CAPSULE = true,
  MOBILE_TRADE_ROOM = true, MOBILE_BATTLE_ROOM = true,
  BATTLE_TOWER_BATTLE_ROOM = true, BATTLE_TOWER_ELEVATOR = true, BATTLE_TOWER_HALLWAY = true,
  FAST_SHIP_1F = true, FAST_SHIP_B1F = true, FAST_SHIP_CABINS_NNW_NNE_NE = true,
  FAST_SHIP_CABINS_SE_SSE_CAPTAINS_CABIN = true, FAST_SHIP_CABINS_SW_SSW_NW = true,
}

-- Elevator cars: their 0xff door reaches every floor with a door into them.
C.elevators = { "GOLDENROD_DEPT_STORE_ELEVATOR", "CELADON_DEPT_STORE_ELEVATOR" }

local function cells(list, map, req, id, note, pass)
  local out = {}
  for _, c in ipairs(list) do
    out[#out + 1] = { id = id, map = map, x = c[1], y = c[2], req = req, note = note, pass = pass }
  end
  return out
end

C.obstacles = {}
local function obstacle(map, xy, req, id, note, pass)
  for _, o in ipairs(cells(xy, map, req, id, note, pass)) do C.obstacles[#C.obstacles + 1] = o end
end

-- NewBarkTown.asm coord_events 1,8 / 1,9: the teacher stops you leaving west
obstacle("NEW_BARK_TOWN", { { 1, 8 }, { 1, 9 } }, "STARTER", "new_bark_teacher")
-- ElmsLab.asm LabTryToLeaveScript (scene CANT_LEAVE)
obstacle("ELMS_LAB", { { 4, 6 }, { 5, 6 } }, "STARTER", "elms_lab_cant_leave")
-- Route32.asm Route32CooltrainerMStopsYouScene until the Togepi egg. The
-- scene pushes you two steps UP (Movement_Route32CooltrainerMPushesYouBackToViolet),
-- so heading north is never stopped: the gate is one-way.
obstacle("ROUTE_32", { { 18, 8 } }, "ROUTE32_OPEN", "route32_cooltrainer", nil, "up")
-- AzaleaTown.asm: the Slowpoke Tail Rocket at the well until Kurt goes in
-- (Kurt1 sets EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET, but only before the
-- well is cleared). With the well cleared first, the mod's guard sets the
-- flag itself (mod/orderguards.lua, ADR 0020), so either opens the way. One
-- derived name (WELL_ROCKET_GONE, below) so the strand check can pin it.
obstacle("AZALEA_TOWN", { { 31, 9 } }, "WELL_ROCKET_GONE", "azalea_well_rocket")
-- Route36.asm SudowoodoScript: checkitem SQUIRTBOTTLE
obstacle("ROUTE_36", { { 35, 9 } }, "SQUIRTBOTTLE", "sudowoodo")
-- EcruteakGym.asm SCENE_ECRUTEAKGYM_FORCED_TO_LEAVE: until the beasts run
-- (BurnedTowerB1F.asm), entering the gym sends you out (EcruteakGymClosed:
-- warp ECRUTEAK_CITY, 6, 27; a forced edge below). The interior is closed.
-- The gate is the whole row above the entrance mats: the gym floor has a
-- way round the gramps, but the scene sends you out on entry.
local gymRow = {}
for x = 0, 9 do gymRow[#gymRow + 1] = { x, 16 } end
obstacle("ECRUTEAK_GYM", gymRow, "RELEASED_BEASTS", "ecruteak_gym_closed")
-- EcruteakTinTowerEntrance.asm: two sages until the Clear Bell rings
obstacle("ECRUTEAK_TIN_TOWER_ENTRANCE", { { 4, 6 }, { 5, 6 }, { 4, 7 }, { 5, 7 } }, "CLEAR_BELL", "tin_tower_sages")
-- WiseTriosRoom.asm: the east door is two tiles, (7,4) and (7,5). Stepping
-- onto (7,4) runs coord_event SCENE_WISETRIOSROOM_SAGE_BLOCKS
-- (WiseTriosRoom_CannotEnterTinTowerScript), which walks you two steps back
-- west; it does not check the bell, and only Koji clears it
-- (EVENT_KOJI_ALLOWS_YOU_PASSAGE_TO_TIN_TOWER, setscene NOOP), and Koji only
-- appears with the Clear Bell. Sage3 stands on (7,5) until you carry the
-- Clear Bell (wise_trio_1 below). So walking out east needs CLEAR_BELL. A
-- player who arrives on (7,4) through the door may step straight back out
-- (a coord event fires on a step onto the cell, not on arrival): `pass =
-- "out"` gates only the walk in, not leaving the cell or its warp.
obstacle("WISE_TRIOS_ROOM", { { 7, 4 } }, "CLEAR_BELL", "wise_trio_door_scene", nil, "out")
-- MahoganyTown.asm: the Rage Candy Bar merchant blocks Route 44 until the
-- Radio Tower takeover (EVENT_MAHOGANY_TOWN_POKEFAN_M_BLOCKS_EAST)
obstacle("MAHOGANY_TOWN", { { 19, 8 }, { 19, 9 } }, "TAKEOVER", "rage_candy_merchant")
-- RadioTower2F.asm black belt on the stairs (EVENT_RADIO_TOWER_BLACKBELT_BLOCKS_STAIRS)
obstacle("RADIO_TOWER_2F", { { 0, 1 } }, "TAKEOVER", "radio_tower_blackbelt")
-- VictoryRoadGate.asm: badge check, and the two black belts
obstacle("VICTORY_ROAD_GATE", { { 10, 11 } }, "EIGHT_BADGES", "victory_road_badge_check")
obstacle("VICTORY_ROAD_GATE", { { 7, 5 } }, "MT_SILVER_OPEN", "route28_blackbelt")
obstacle("VICTORY_ROAD_GATE", { { 12, 5 } }, "SNORLAX_AWAKE", "route22_blackbelt")
-- VermilionCity.asm VermilionSnorlax in front of Diglett's Cave: a big
-- object, so (34,8)-(35,9) (catalog.bigMovements; full 4242 shipped a
-- pocket through (35,9) when only (34,8) was gated)
obstacle("VERMILION_CITY", { { 34, 8 }, { 35, 8 }, { 34, 9 }, { 35, 9 } }, "POKE_FLUTE", "snorlax")
-- GoldenrodCity.asm Rocket3/5/6 (EVENT_RADIO_TOWER_ROCKET_TAKEOVER): stand in
-- front of the Game Corner / Pokemon Center pocket, the Flower Shop and the
-- PP speech house while the Rockets hold the tower
local DURING_TAKEOVER_ONLY = { any = { { none = "TAKEOVER" }, "CLEARED_RADIO_TOWER" } }
obstacle("GOLDENROD_CITY", { { 16, 23 } }, DURING_TAKEOVER_ONLY, "goldenrod_rocket_3")
obstacle("GOLDENROD_CITY", { { 29, 7 } }, DURING_TAKEOVER_ONLY, "goldenrod_rocket_5")
obstacle("GOLDENROD_CITY", { { 31, 10 } }, DURING_TAKEOVER_ONLY, "goldenrod_rocket_6")
-- Rocket4 (29,20) closes the corridor beside Rocket1 (28,20,
-- EVENT_GOLDENROD_CITY_ROCKET_TAKEOVER) only while both stand there
obstacle("GOLDENROD_CITY", { { 29, 20 } }, DURING_TAKEOVER_ONLY, "goldenrod_rocket_4")
-- SlowpokeWellB1F.asm: the Rockets (EVENT_SLOWPOKE_WELL_ROCKETS) leave after Proton
obstacle("SLOWPOKE_WELL_B1F", { { 5, 2 } }, "CLEARED_SLOWPOKE_WELL", "slowpoke_well_rocket")
-- OlivinePort.asm sailor on the gangway until the Hall of Fame
obstacle("OLIVINE_PORT", { { 7, 15 } }, "BEAT_ELITE_FOUR", "olivine_port_sailor")
-- VermilionPort.asm VermilionPortWalkUpToShipScript turns you back without a ticket
obstacle("VERMILION_PORT", { { 7, 11 } }, "SS_TICKET", "vermilion_port_gangway")
-- Object gates found by `luajit tools/audit.lua --groups` (every permanent
-- object solid, then each event-flag group): objects present at a new game
-- (their flag is not in InitializeEventsScript) until a script sets the flag.
-- Route30.asm: Joey's battle demo (Joey 5,26 and two Pokemon) stands in the
-- west column until ElmAfterTheftScript (giving Elm the egg) sets
-- EVENT_ROUTE_30_BATTLE. The east path stays open, so this only reroutes.
obstacle("ROUTE_30", { { 5, 24 }, { 5, 25 }, { 5, 26 } }, "GAVE_EGG", "route30_battle_demo")
-- AzaleaTown.asm AzaleaTownRocket2 (EVENT_SLOWPOKE_WELL_ROCKETS) until the well is cleared
obstacle("AZALEA_TOWN", { { 10, 16 } }, "CLEARED_SLOWPOKE_WELL", "azalea_rocket_2")
-- BlackthornCity.asm: the gramps blocks Dragon's Den until Clair is beaten
-- (BlackthornGymClairScript), the super nerd blocks the gym until the Radio
-- Tower is cleared (RadioTower5FRocketBossScript)
obstacle("BLACKTHORN_CITY", { { 20, 2 } }, "BEAT_CLAIR", "blackthorn_gramps_dragons_den")
obstacle("BLACKTHORN_CITY", { { 18, 12 } }, "CLEARED_RADIO_TOWER", "blackthorn_super_nerd_gym")
-- MahoganyTown.asm: the pokefan blocks the gym until the hideout's electrodes
-- fall (RocketBaseElectrodeScript)
obstacle("MAHOGANY_TOWN", { { 6, 14 } }, "CLEARED_ROCKET_HIDEOUT", "mahogany_pokefan_gym")
-- Route5.asm / Route6.asm: the pokefan blocks the Underground Path until the
-- power is back (PowerPlantManager)
obstacle("ROUTE_5", { { 17, 16 } }, "POWER_RESTORED", "route5_pokefan_underground")
obstacle("ROUTE_6", { { 17, 4 } }, "POWER_RESTORED", "route6_pokefan_underground")
-- WiseTriosRoom.asm WiseTriosRoomWiseTrioCallback: the first trio stands in the
-- way unless you carry the Clear Bell (then the second trio, who do not block)
obstacle("WISE_TRIOS_ROOM", { { 6, 2 }, { 6, 7 }, { 7, 5 } }, "CLEAR_BELL", "wise_trio_1")
-- GoldenrodMagnetTrainStation.asm / SaffronMagnetTrainStation.asm officer in
-- the turnstile: checks the Pass and EVENT_RESTORED_POWER_TO_KANTO
obstacle("GOLDENROD_MAGNET_TRAIN_STATION", { { 9, 9 } }, { "PASS", "POWER_RESTORED" }, "goldenrod_train_officer")
obstacle("SAFFRON_MAGNET_TRAIN_STATION", { { 9, 9 } }, { "PASS", "POWER_RESTORED" }, "saffron_train_officer")
-- Route16Gate.asm / Route17Route18Gate.asm bicycle checks
obstacle("ROUTE_16_GATE", { { 5, 4 }, { 5, 5 } }, "BICYCLE", "route16_bicycle_check")
obstacle("ROUTE_17_ROUTE_18_GATE", { { 5, 4 }, { 5, 5 } }, "BICYCLE", "route18_bicycle_check")

-- changeblock patches (x, y in cells, as the changeblock macro takes them)
C.patches = {
  -- MahoganyMart1F.asm: Lance uncovers the stairs to the Rocket hideout
  { id = "mahogany_mart_stairs", map = "MAHOGANY_MART_1F", x = 6, y = 2, block = 0x1e, mode = "open", req = "HELP_LANCE" },
  -- TeamRocketBaseB2F.asm transmitter door (EVENT_LEARNED_HAIL_GIOVANNI)
  { id = "rocket_b2f_door", map = "TEAM_ROCKET_BASE_B2F", x = 14, y = 12, block = 0x07, mode = "open", req = "HAIL_GIOVANNI" },
  -- TeamRocketBaseB3F.asm Giovanni's office door (both passwords)
  { id = "rocket_b3f_door", map = "TEAM_ROCKET_BASE_B3F", x = 10, y = 8, block = 0x07, mode = "open", req = "ROCKET_PASSWORDS" },
  -- RadioTower3F.asm card key shutter
  { id = "radio_3f_shutter", map = "RADIO_TOWER_3F", x = 14, y = 2, block = 0x2a, mode = "open", req = "CARD_KEY" },
  { id = "radio_3f_shutter_floor", map = "RADIO_TOWER_3F", x = 14, y = 4, block = 0x01, mode = "open", req = "CARD_KEY" },
  -- GoldenrodUnderground.asm basement door (EVENT_USED_BASEMENT_KEY)
  { id = "basement_door", map = "GOLDENROD_UNDERGROUND", x = 18, y = 6, block = 0x3d, mode = "close", req = "BASEMENT_KEY" },
  -- GoldenrodDeptStoreB1F.asm boxes cleared once the director has the card key
  { id = "dept_b1f_boxes", map = "GOLDENROD_DEPT_STORE_B1F", x = 16, y = 4, block = 0x0d, mode = "open", req = "CARD_KEY" },
  -- BurnedTower1F.asm: the hole opens after the rival battle; the ladder down
  -- is there until the beasts run (it only matters before then)
  { id = "burned_1f_hole", map = "BURNED_TOWER_1F", x = 10, y = 8, block = 0x32, mode = "close", req = "BURNED_RIVAL" },
  { id = "burned_1f_ladder", map = "BURNED_TOWER_1F", x = 6, y = 14, block = 0x09, mode = "open" },
  -- BurnedTowerB1F.asm: the ladder up appears after the beasts run
  { id = "burned_b1f_ladder", map = "BURNED_TOWER_B1F", x = 6, y = 14, block = 0x02, mode = "close", req = "RELEASED_BEASTS" },
  -- TinTower1F.asm: stairs hidden until the Rainbow Wing
  { id = "tin_tower_stairs", map = "TIN_TOWER_1F", x = 10, y = 2, block = 0x09, mode = "close", req = "RAINBOW_WING" },
  -- BlackthornGym1F.asm BlackthornGym1FBouldersCallback: boulders pushed
  -- down the 2F holes become the bridges to Clair. Each needs its own 2F
  -- boulder pushed (BlackthornGym2F stonetable: BOULDER1 (8,2) -> hole 8,3 ->
  -- bridge 8,2; BOULDER2 (2,3) -> hole 2,5 -> bridge 2,4; BOULDER3 (6,16) ->
  -- hole 8,7 -> bridge 8,6), so the bridge waits for a BLACKTHORN_BOULDER_<n>
  -- key area on 2F (the push itself is assumed solvable with Strength)
  { id = "blackthorn_boulder_1", map = "BLACKTHORN_GYM_1F", x = 8, y = 2, block = 0x3b, mode = "open", req = "BLACKTHORN_BOULDER_1" },
  { id = "blackthorn_boulder_2", map = "BLACKTHORN_GYM_1F", x = 2, y = 4, block = 0x3a, mode = "open", req = "BLACKTHORN_BOULDER_2" },
  { id = "blackthorn_boulder_3", map = "BLACKTHORN_GYM_1F", x = 8, y = 6, block = 0x3b, mode = "open", req = "BLACKTHORN_BOULDER_3" },
  -- CeladonDeptStore6F.asm: rooftop stairs always walled off
  { id = "celadon_roof_stairs", map = "CELADON_DEPT_STORE_6F", x = 12, y = 0, block = 0x03, mode = "close" },
}
-- RuinsOfAlph{Kabuto,Omanyte,Aerodactyl,HoOh}Chamber.asm *HiddenDoorsCallback:
-- the floor at blocks (2,2)/(4,2) stays solid until EVENT_SOLVED_*_PUZZLE (then
-- it is the pit into the Inner Chamber), and the wall at (4,0) stays closed
-- until EVENT_WALL_OPENED_IN_*_CHAMBER (engine/events/unown_walls.asm: Ho-Oh
-- in the party, a Water Stone, ...; not modelled, so never: it only leads to
-- the optional item rooms). The puzzles are manual key areas below.
for _, c in ipairs({ { "KABUTO", "RUINS_OF_ALPH_KABUTO_CHAMBER" }, { "OMANYTE", "RUINS_OF_ALPH_OMANYTE_CHAMBER" },
    { "AERODACTYL", "RUINS_OF_ALPH_AERODACTYL_CHAMBER" }, { "HO_OH", "RUINS_OF_ALPH_HO_OH_CHAMBER" } }) do
  local name, map = c[1], c[2]
  C.patches[#C.patches + 1] = { id = "ruins_" .. name:lower() .. "_floor_left", map = map, x = 2, y = 2, block = 0x01,
    mode = "close", req = "UNOWN_PUZZLE_" .. name }
  C.patches[#C.patches + 1] = { id = "ruins_" .. name:lower() .. "_floor_right", map = map, x = 4, y = 2, block = 0x02,
    mode = "close", req = "UNOWN_PUZZLE_" .. name }
  C.patches[#C.patches + 1] = { id = "ruins_" .. name:lower() .. "_wall", map = map, x = 4, y = 0, block = 0x2e,
    mode = "close", req = "RUINS_WALL_" .. name }
end
-- Route19.asm Route19ClearRocksCallback (until EVENT_CINNABAR_ROCKS_CLEARED,
-- which Route20.asm sets on entry)
for i, xy in ipairs({ { 6, 6 }, { 8, 6 }, { 10, 6 }, { 12, 8 }, { 4, 8 }, { 10, 10 } }) do
  C.patches[#C.patches + 1] = { id = "route19_rock_" .. i, map = "ROUTE_19", x = xy[1], y = xy[2],
    block = 0x7a, mode = "close", req = "ROCKS_CLEARED" }
end
-- GoldenrodUndergroundSwitchRoomEntrances.asm ugdoor_def 1-11: the shutters.
-- The switch puzzle is not modelled step by step: reaching the switches opens
-- them all (docs/logic.md, assumptions).
for i, d in ipairs({ { 16, 6, 0x2d }, { 10, 6, 0x2d }, { 2, 6, 0x2d }, { 2, 10, 0x2d }, { 10, 10, 0x2d },
    { 16, 10, 0x2d }, { 12, 6, 0x2a }, { 12, 8, 0x2d }, { 6, 6, 0x2a }, { 6, 8, 0x2d }, { 12, 10, 0x2a },
    { 12, 12, 0x2d }, { 6, 10, 0x2a }, { 6, 12, 0x2d }, { 18, 10, 0x2a }, { 18, 12, 0x2d } }) do
  C.patches[#C.patches + 1] = { id = "ug_shutter_" .. i, map = "GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES",
    x = d[1], y = d[2], block = d[3], mode = "open", req = "UG_SWITCHES" }
end

-- The switch puzzle (GoldenrodUndergroundSwitchRoomEntrances.asm). Switch
-- 1/2/3 (bg_event 16,1 / 10,1 / 2,1) add 1/2/3 to wUndergroundSwitchPositions,
-- and each position opens some shutters and closes others
-- (_UpdateDoors .Position0-6), leaving the rest as they were, so the result
-- depends on the order. EVENT_DOOR_<n>_OPEN mirrors each shutter. The path
-- from the switches (below warp 1) to the warehouse door (22,10) is open when
-- one of these shutter sets is open (every minimal set, from the region
-- graph with one name per ugdoor). From all off, the only order that gets
-- there is 3, 2, 1 (opens 3,5,6,8,9,11); switching every switch off first
-- closes them all (position 0). The Emergency Switch (20,11) gives the same
-- set, but it is on the warehouse side.
local function doorsOpen(...)
  local out = {}
  for i, n in ipairs({ ... }) do out[i] = "EVENT_DOOR_" .. n .. "_OPEN" end
  return out
end
local UG_PATH_OPEN = { any = {
  doorsOpen(1, 6, 11), doorsOpen(2, 6, 7, 11), doorsOpen(3, 6, 7, 8, 11), doorsOpen(2, 5, 9, 11),
  doorsOpen(1, 5, 7, 9, 11), doorsOpen(3, 5, 8, 9, 11), doorsOpen(3, 4, 5, 6, 7, 10, 11), doorsOpen(3, 4, 9, 10, 11),
  doorsOpen(2, 4, 8, 9, 10, 11), doorsOpen(1, 4, 7, 8, 9, 10, 11),
} }
local UG_SEQUENCE = {
  reset = "turn every switch that is ON off first (the last one off closes every shutter)",
  { flag = "EVENT_SWITCH_3", x = 2, y = 1, facing = "up", label = "Switch 3" },
  { flag = "EVENT_SWITCH_2", x = 10, y = 1, facing = "up", label = "Switch 2" },
  { flag = "EVENT_SWITCH_1", x = 16, y = 1, facing = "up", label = "Switch 1" },
}

-- Key areas. Each grants what its script sets.
C.keyAreas = {
  -- Johto
  { id = "MOM", map = "PLAYERS_HOUSE_1F", x = 7, y = 4, grants = { "POKEGEAR" }, note = "MeetMomScript: setflag ENGINE_POKEGEAR" },
  -- ElmsLabWalkUpToElmScript walks you to Elm on entry and LabTryToLeaveScript
  -- keeps you until you choose, so the starter is granted at the lab door
  { id = "STARTER", map = "ELMS_LAB", x = 4, y = 10, grants = { "STARTER" }, note = "ElmDirectionsScript: EVENT_GOT_A_POKEMON_FROM_ELM" },
  { id = "MR_POKEMON", map = "MR_POKEMONS_HOUSE", x = 6, y = 5, req = "STARTER", grants = { "MYSTERY_EGG", "POKEDEX" } },
  { id = "ELM_EGG", map = "ELMS_LAB", x = 5, y = 2, req = "MYSTERY_EGG", grants = { "GAVE_EGG", "BALLS" },
    note = "EVENT_GAVE_MYSTERY_EGG_TO_ELM; then SCENE_ELMSLAB_AIDE_GIVES_POKE_BALLS (giveitem POKE_BALL, 5)" },
  { id = "FALKNER", map = "VIOLET_GYM", x = 5, y = 1, req = "STARTER", grants = { "ZEPHYR" } },
  { id = "VIOLET_AIDE", map = "VIOLET_POKECENTER_1F", x = 4, y = 3, req = "ZEPHYR", grants = { "ROUTE32_OPEN" },
    note = "Elm's aide (SPECIALCALL_ASSISTANT after Falkner) gives the Togepi egg; Route 32 scene changes" },
  { id = "KURT", map = "KURTS_HOUSE", x = 3, y = 2, grants = { "KURT_TALKED" }, note = "Kurt1: hides the well Rocket" },
  { id = "SLOWPOKE_WELL", map = "SLOWPOKE_WELL_B1F", x = 5, y = 2, req = "STARTER", grants = { "CLEARED_SLOWPOKE_WELL" } },
  { id = "BUGSY", map = "AZALEA_GYM", x = 5, y = 7, req = "STARTER", grants = { "HIVE" } },
  { id = "ILEX_CUT", map = "ILEX_FOREST", x = 7, y = 28, req = "CLEARED_SLOWPOKE_WELL", grants = { "HM_CUT" },
    note = "apprentice and Farfetch'd appear after the well; herding them earns HM01" },
  { id = "WHITNEY", map = "GOLDENROD_GYM", x = 8, y = 3, req = "STARTER", grants = { "PLAIN" } },
  { id = "BICYCLE", map = "GOLDENROD_BIKE_SHOP", x = 7, y = 2, grants = { "BICYCLE" } },
  -- RadioTower1F.asm: the quiz woman is hidden by EVENT_GOLDENROD_CITY_CIVILIANS
  -- during the takeover (ADR 0023)
  { id = "RADIO_CARD", map = "RADIO_TOWER_1F", x = 12, y = 6, req = DURING_TAKEOVER_ONLY, grants = { "RADIO_CARD" } },
  { id = "FLORIA", map = "ROUTE_36", x = 33, y = 12, grants = { "MET_FLORIA" } },
  { id = "SQUIRTBOTTLE", map = "GOLDENROD_FLOWER_SHOP", x = 2, y = 4, req = { "MET_FLORIA", "PLAIN" }, grants = { "SQUIRTBOTTLE" } },
  { id = "SUDOWOODO", map = "ROUTE_36", x = 35, y = 9, req = { "SQUIRTBOTTLE", "STARTER" }, grants = { "TM_ROCK_SMASH" },
    note = "Route36RockSmashGuyScript gives TM08 once Sudowoodo is fought" },
  { id = "BURNED_RIVAL", map = "BURNED_TOWER_1F", x = 11, y = 9, req = "STARTER", grants = { "BURNED_RIVAL" },
    note = "EVENT_HOLE_IN_BURNED_TOWER" },
  { id = "BEASTS", map = "BURNED_TOWER_B1F", x = 10, y = 6, grants = { "RELEASED_BEASTS" } },
  { id = "MORTY", map = "ECRUTEAK_GYM", x = 5, y = 1, req = "STARTER", grants = { "FOG" } },
  { id = "HM_SURF", map = "DANCE_THEATER", x = 7, y = 10, req = "STARTER", grants = { "HM_SURF" }, note = "after the five Kimono Girls" },
  { id = "HM_STRENGTH", map = "OLIVINE_CAFE", x = 4, y = 3, grants = { "HM_STRENGTH" } },
  { id = "JASMINE_LIGHTHOUSE", map = "OLIVINE_LIGHTHOUSE_6F", x = 8, y = 8, grants = { "JASMINE_EXPLAINED" } },
  { id = "SECRETPOTION", map = "CIANWOOD_PHARMACY", x = 2, y = 3, req = "JASMINE_EXPLAINED", grants = { "SECRETPOTION" } },
  { id = "AMPHY", map = "OLIVINE_LIGHTHOUSE_6F", x = 8, y = 8, req = "SECRETPOTION", grants = { "JASMINE_RETURNED" } },
  { id = "JASMINE", map = "OLIVINE_GYM", x = 5, y = 3, req = { "JASMINE_RETURNED", "STARTER" }, grants = { "MINERAL" } },
  { id = "CHUCK", map = "CIANWOOD_GYM", x = 4, y = 1, req = "STARTER", grants = { "STORM" } },
  { id = "HM_FLY", map = "CIANWOOD_CITY", x = 10, y = 46, req = "STORM", grants = { "HM_FLY" }, note = "CianwoodCityChucksWife" },
  { id = "LAKE_LANCE", map = "LAKE_OF_RAGE", x = 21, y = 28, req = { "SURF", "STARTER" }, grants = { "HELP_LANCE" },
    note = "Red Gyarados, then Lance (EVENT_DECIDED_TO_HELP_LANCE)" },
  { id = "ROCKET_PASSWORDS", map = "TEAM_ROCKET_BASE_B3F", x = 21, y = 7, req = "STARTER", grants = { "ROCKET_PASSWORDS" },
    note = "GruntF5Script / GruntM28Script" },
  { id = "HAIL_GIOVANNI", map = "TEAM_ROCKET_BASE_B3F", x = 7, y = 2, grants = { "HAIL_GIOVANNI" }, note = "RocketBaseMurkrow" },
  { id = "HIDEOUT", map = "TEAM_ROCKET_BASE_B2F", x = 7, y = 7, req = "STARTER", grants = { "CLEARED_ROCKET_HIDEOUT", "HM_WHIRLPOOL" },
    note = "RocketBaseElectrodeScript: Lance gives HM06" },
  { id = "PRYCE", map = "MAHOGANY_GYM", x = 5, y = 3, req = "STARTER", grants = { "GLACIER" } },
  { id = "FAKE_DIRECTOR", map = "RADIO_TOWER_5F", x = 0, y = 3, req = "TAKEOVER", grants = { "BASEMENT_KEY" } },
  { id = "UG_SWITCHES", map = "GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES", x = 10, y = 1, grants = { "UG_SWITCHES" },
    manual = true, label = "Underground switch puzzle", note = "the three switches open the shutters (ugdoor_def 1-11)",
    solved = UG_PATH_OPEN, sequence = UG_SEQUENCE },
  -- EmergencySwitchScript (bg_event 20,11, on the warehouse side): from any
  -- state it sets position 7, which opens shutters 3,5,6,8,9,11 and closes
  -- the rest, the same set as switches 3, 2, 1, so the path between the
  -- warehouse and the switches opens from this side too (and stays open;
  -- the script leaves the position at 6). Flipping it again (when
  -- EVENT_EMERGENCY_SWITCH is set) closes everything.
  { id = "UG_EMERGENCY_SWITCH", map = "GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES", x = 20, y = 11,
    grants = { "UG_SWITCHES" }, manual = true, label = "Underground emergency switch",
    panel = { x = 20, y = 11, facing = "up" }, solved = UG_PATH_OPEN,
    sequence = { reset = "only when EVENT_EMERGENCY_SWITCH is not set (a second flip closes every shutter)",
      { flag = "EVENT_EMERGENCY_SWITCH", x = 20, y = 11, facing = "up", label = "Emergency switch" } },
    note = "the switch on the warehouse side opens the same shutters as 3, 2, 1" },
  { id = "DIRECTOR", map = "GOLDENROD_UNDERGROUND_WAREHOUSE", x = 12, y = 8, req = "TAKEOVER", grants = { "CARD_KEY" } },
  -- RadioTower5F.asm: the boss's coord event (16,5) runs only in
  -- SCENE_RADIOTOWER5F_ROCKET_BOSS, which FakeDirectorScript sets as it hands
  -- over the Basement Key (johto 606 AI run): BASEMENT_KEY stands for it
  { id = "RADIO_TOWER", map = "RADIO_TOWER_5F", x = 16, y = 5, req = { "TAKEOVER", "STARTER", "BASEMENT_KEY" },
    grants = { "CLEARED_RADIO_TOWER", "CLEAR_BELL" }, note = "RadioTower5FRocketBossScript" },
  -- No Tin Tower key area: Suicune grants nothing, and the RAINBOW_WING
  -- (TinTower1FSage5Script) needs EVENT_BEAT_ELITE_FOUR and all three beasts
  -- owned (special BeastsCheck), so it is never counted (ADR 0010). The
  -- tin_tower_stairs patch above stays closed in the logic.
  { id = "HM_WATERFALL", map = "ICE_PATH_1F", x = 31, y = 7, grants = { "HM_WATERFALL" } },
  { id = "CLAIR", map = "BLACKTHORN_GYM_1F", x = 5, y = 3, req = "STARTER", grants = { "BEAT_CLAIR" } },
  { id = "RISING", map = "DRAGON_SHRINE", x = 5, y = 1, req = "BEAT_CLAIR", grants = { "RISING" }, note = "DragonShrineTakeTestScript" },
  { id = "ELITE_FOUR", map = "WILLS_ROOM", x = 5, y = 7, req = "STARTER", grants = { "BEAT_ELITE_FOUR" } },
  { id = "SS_TICKET", map = "ELMS_LAB", x = 5, y = 2, req = "BEAT_ELITE_FOUR", grants = { "SS_TICKET" } },
  -- Strength boulders that fall through a hole and change the floor below
  -- (the push from where the boulder stands is assumed solvable). x, y is the
  -- boulder's start cell, hole the warp tile it must go down, done the
  -- boulder object's event flag (set when it disappears down the hole)
  { id = "BLACKTHORN_BOULDER_1", map = "BLACKTHORN_GYM_2F", x = 8, y = 2, req = "STRENGTH", grants = { "BLACKTHORN_BOULDER_1" },
    hole = { x = 8, y = 3 }, done = "EVENT_BOULDER_IN_BLACKTHORN_GYM_1",
    manual = true, label = "Blackthorn Gym boulder 1", solved = "EVENT_BOULDER_IN_BLACKTHORN_GYM_1" },
  { id = "BLACKTHORN_BOULDER_2", map = "BLACKTHORN_GYM_2F", x = 2, y = 3, req = "STRENGTH", grants = { "BLACKTHORN_BOULDER_2" },
    hole = { x = 2, y = 5 }, done = "EVENT_BOULDER_IN_BLACKTHORN_GYM_2",
    manual = true, label = "Blackthorn Gym boulder 2", solved = "EVENT_BOULDER_IN_BLACKTHORN_GYM_2" },
  { id = "BLACKTHORN_BOULDER_3", map = "BLACKTHORN_GYM_2F", x = 6, y = 16, req = "STRENGTH", grants = { "BLACKTHORN_BOULDER_3" },
    hole = { x = 8, y = 7 }, done = "EVENT_BOULDER_IN_BLACKTHORN_GYM_3",
    manual = true, label = "Blackthorn Gym boulder 3", solved = "EVENT_BOULDER_IN_BLACKTHORN_GYM_3" },
  -- IcePathB1F.asm stonetable: boulder n on hole warp n+2 clears
  -- EVENT_BOULDER_IN_ICE_PATH_<n>A, and that boulder appears on B2F's ice
  -- (catalog.iceStoppers)
  { id = "ICE_PATH_BOULDER_1", map = "ICE_PATH_B1F", x = 11, y = 7, req = "STRENGTH", grants = { "ICE_PATH_BOULDER_1" },
    hole = { x = 11, y = 2 }, done = "EVENT_BOULDER_IN_ICE_PATH_1",
    manual = true, label = "Ice Path boulder 1", solved = "EVENT_BOULDER_IN_ICE_PATH_1" },
  { id = "ICE_PATH_BOULDER_2", map = "ICE_PATH_B1F", x = 7, y = 8, req = "STRENGTH", grants = { "ICE_PATH_BOULDER_2" },
    hole = { x = 4, y = 7 }, done = "EVENT_BOULDER_IN_ICE_PATH_2",
    manual = true, label = "Ice Path boulder 2", solved = "EVENT_BOULDER_IN_ICE_PATH_2" },
  { id = "ICE_PATH_BOULDER_3", map = "ICE_PATH_B1F", x = 8, y = 9, req = "STRENGTH", grants = { "ICE_PATH_BOULDER_3" },
    hole = { x = 5, y = 12 }, done = "EVENT_BOULDER_IN_ICE_PATH_3",
    manual = true, label = "Ice Path boulder 3", solved = "EVENT_BOULDER_IN_ICE_PATH_3" },
  { id = "ICE_PATH_BOULDER_4", map = "ICE_PATH_B1F", x = 17, y = 7, req = "STRENGTH", grants = { "ICE_PATH_BOULDER_4" },
    hole = { x = 12, y = 13 }, done = "EVENT_BOULDER_IN_ICE_PATH_4",
    manual = true, label = "Ice Path boulder 4", solved = "EVENT_BOULDER_IN_ICE_PATH_4" },
  -- Kanto
  { id = "POWER_PLANT", map = "POWER_PLANT", x = 14, y = 10, grants = { "MET_MANAGER" } },
  { id = "CERULEAN_GRUNT", map = "CERULEAN_GYM", x = 7, y = 13, req = "MET_MANAGER", grants = { "GRUNT_RAN" },
    note = "SCENE_CERULEANGYM_GRUNT_RUNS_OUT sets Misty's date" },
  { id = "MACHINE_PART", map = "CERULEAN_GYM", x = 3, y = 8, req = "MET_MANAGER", grants = { "MACHINE_PART" } },
  { id = "POWER_RESTORED", map = "POWER_PLANT", x = 14, y = 10, req = "MACHINE_PART", grants = { "POWER_RESTORED" } },
  { id = "MISTY_DATE", map = "ROUTE_25", x = 42, y = 6, req = "GRUNT_RAN", grants = { "MISTY_BACK" } },
  { id = "MISTY", map = "CERULEAN_GYM", x = 5, y = 3, req = { "MISTY_BACK", "STARTER" }, grants = { "CASCADE" } },
  { id = "BROCK", map = "PEWTER_GYM", x = 5, y = 1, req = "STARTER", grants = { "BOULDER" } },
  { id = "SURGE", map = "VERMILION_GYM", x = 5, y = 2, req = "STARTER", grants = { "THUNDER" } },
  { id = "ERIKA", map = "CELADON_GYM", x = 5, y = 3, req = "STARTER", grants = { "RAINBOW" } },
  { id = "JANINE", map = "FUCHSIA_GYM", x = 1, y = 10, req = "STARTER", grants = { "SOUL" } },
  { id = "SABRINA", map = "SAFFRON_GYM", x = 9, y = 8, req = "STARTER", grants = { "MARSH" } },
  { id = "BLAINE", map = "SEAFOAM_GYM", x = 5, y = 2, req = "STARTER", grants = { "VOLCANO" } },
  { id = "CINNABAR_BLUE", map = "CINNABAR_ISLAND", x = 9, y = 6, grants = { "BLUE_AT_GYM" }, note = "CinnabarIslandBlue clears EVENT_VIRIDIAN_GYM_BLUE" },
  { id = "BLUE", map = "VIRIDIAN_GYM", x = 5, y = 3, req = { "BLUE_AT_GYM", "STARTER" }, grants = { "EARTH" } },
  { id = "EXPN_CARD", map = "LAV_RADIO_TOWER_1F", x = 9, y = 1, req = "POWER_RESTORED", grants = { "EXPN_CARD" } },
  { id = "SNORLAX", map = "VERMILION_CITY", x = 34, y = 8, req = { "POKE_FLUTE", "STARTER" }, grants = { "SNORLAX_AWAKE" } },
  -- CopycatsHouse2F.asm: she only mentions the lost doll (the flag the Fan
  -- Club checks) after the machine part is back (ADR 0023)
  { id = "COPYCAT_MET", map = "COPYCATS_HOUSE_2F", x = 4, y = 3, req = "POWER_RESTORED", grants = { "MET_COPYCAT" } },
  { id = "LOST_ITEM", map = "POKEMON_FAN_CLUB", x = 2, y = 4, req = { "MET_COPYCAT", "POWER_RESTORED" }, grants = { "LOST_ITEM" } },
  { id = "PASS", map = "COPYCATS_HOUSE_2F", x = 4, y = 3, req = "LOST_ITEM", grants = { "PASS" } },
  { id = "ROUTE_20", map = "ROUTE_20", anywhere = true, grants = { "ROCKS_CLEARED" }, note = "Route20ClearRocksCallback" },
  { id = "OAK", map = "OAKS_LAB", x = 4, y = 2, req = "ALL_BADGES", grants = { "MT_SILVER_OPEN" } },
  { id = "RED", map = "SILVER_CAVE_ROOM_3", x = 9, y = 10, req = { "BEAT_ELITE_FOUR", "STARTER" }, grants = { "BEAT_RED" },
    note = "EVENT_RED_IN_MT_SILVER is cleared at the Hall of Fame" },
}

-- Optional key areas: sources a player may use but never has to visit.
-- Marts with any ball in stock (data/items/marts.asm), and the rods.
local function optional(id, map, x, y, grants, r, note)
  C.keyAreas[#C.keyAreas + 1] = { id = id, map = map, x = x, y = y, grants = grants, req = r,
    optional = true, note = note }
end
-- CherrygroveMart.asm: MART_CHERRYGROVE_DEX (with balls) after EVENT_GAVE_MYSTERY_EGG_TO_ELM
optional("MART_CHERRYGROVE", "CHERRYGROVE_MART", 1, 3, { "BALLS" }, "GAVE_EGG")
-- MahoganyMart1F.asm: the Rocket shopkeeper sells MART_MAHOGANY_1 until Lance comes in
optional("MART_MAHOGANY", "MAHOGANY_MART_1F", 4, 3, { "BALLS" }, { none = "HELP_LANCE" })
for _, m in ipairs({ "VIOLET_MART", "AZALEA_MART", "ECRUTEAK_MART", "OLIVINE_MART", "BLACKTHORN_MART",
    "CERULEAN_MART", "FUCHSIA_MART", "LAVENDER_MART", "PEWTER_MART", "SAFFRON_MART", "VERMILION_MART", "VIRIDIAN_MART" }) do
  optional("MART_" .. m:gsub("_MART$", ""), m, 1, 3, { "BALLS" })
end
optional("MART_GOLDENROD_2F", "GOLDENROD_DEPT_STORE_2F", 13, 6, { "BALLS" }, nil, "Clerk2: MART_GOLDENROD_2F_2")
optional("MART_CELADON_2F", "CELADON_DEPT_STORE_2F", 14, 5, { "BALLS" }, nil, "MART_CELADON_2F_2")
optional("MART_INDIGO_PLATEAU", "INDIGO_PLATEAU_POKECENTER_1F", 11, 7, { "BALLS" })
-- Route32Pokecenter1F.asm / OlivineGoodRodHouse.asm / Route12SuperRodHouse.asm
optional("OLD_ROD", "ROUTE_32_POKECENTER_1F", 1, 4, { "OLD_ROD" })
optional("GOOD_ROD", "OLIVINE_GOOD_ROD_HOUSE", 2, 3, { "GOOD_ROD" })
optional("SUPER_ROD", "ROUTE_12_SUPER_ROD_HOUSE", 5, 3, { "SUPER_ROD" })

-- Manual steps: puzzles the logic treats as always solvable once reached,
-- named so a driver can stop and hand over (logic/manual.lua). Each grants
-- the name its gate needs.
for _, c in ipairs({ { "KABUTO", "RUINS_OF_ALPH_KABUTO_CHAMBER" }, { "OMANYTE", "RUINS_OF_ALPH_OMANYTE_CHAMBER" },
    { "AERODACTYL", "RUINS_OF_ALPH_AERODACTYL_CHAMBER" }, { "HO_OH", "RUINS_OF_ALPH_HO_OH_CHAMBER" } }) do
  -- *ChamberPuzzle (bg_event 3, 2, BGEVENT_UP): read facing up from (3,3)
  C.keyAreas[#C.keyAreas + 1] = { id = "UNOWN_PUZZLE_" .. c[1], map = c[2], x = 3, y = 4,
    grants = { "UNOWN_PUZZLE_" .. c[1] }, optional = true, manual = true,
    label = "Unown puzzle (" .. c[1]:lower() .. ")", panel = { x = 3, y = 2, facing = "up" },
    solved = "EVENT_SOLVED_" .. c[1] .. "_PUZZLE",
    note = "slide the panels into the picture; the floor opens into the Inner Chamber" }
end

-- Travel the warp hook never sees (script warps). The sweep may use these.
C.scriptEdges = {
  -- OlivinePort.asm / VermilionPort.asm board with the S.S. Ticket;
  -- FastShip1F.asm lands you at VERMILION_PORT 7,17 or OLIVINE_PORT 7,23
  { id = "SS_AQUA_EAST", from = { map = "OLIVINE_PORT", x = 7, y = 15 }, to = { map = "VERMILION_PORT", x = 7, y = 17 },
    req = "SS_TICKET" },
  { id = "SS_AQUA_WEST", from = { map = "VERMILION_PORT", x = 7, y = 11 }, to = { map = "OLIVINE_PORT", x = 7, y = 23 },
    req = "SS_TICKET" },
  -- GoldenrodMagnetTrainStation.asm / SaffronMagnetTrainStation.asm
  { id = "MAGNET_TRAIN", from = { map = "GOLDENROD_MAGNET_TRAIN_STATION", x = 11, y = 6 },
    to = { map = "SAFFRON_MAGNET_TRAIN_STATION", x = 11, y = 6 }, req = { "PASS", "POWER_RESTORED" }, twoWay = true },
  -- IndigoPlateauPokecenter1F.asm TeleportGuyScript: warp NEW_BARK_TOWN, 13, 6
  -- (EVENT_TELEPORT_GUY hides him at the Hall of Fame)
  { id = "INDIGO_TELEPORT", from = { map = "INDIGO_PLATEAU_POKECENTER_1F", x = 1, y = 9 },
    to = { map = "NEW_BARK_TOWN", x = 13, y = 6 }, req = { none = "BEAT_ELITE_FOUR" } },
}

-- Static battles (ADR 0010): every script `loadwildmon` a player can meet,
-- as pret wrote it (maps/*.asm). The mod scales them through the
-- script.command hook (Scaling.staticLevel); this list is for drivers.
--   forced   the battle starts without the player choosing it (a scene or a
--            coord event); the others are an object the player talks to
--   escape   false where the battle type forbids running
--            (TryToRunAwayFromBattle: FORCESHINY, TRAP, SUICUNE)
--   flag     set once the battle is done (it does not come back)
--   requires a flag the battle waits for (a scene guard below)
C.staticBattles = {
  { id = "SUICUNE", map = "TIN_TOWER_1F", x = 9, y = 9, species = "SUICUNE", level = 40, forced = true,
    escape = false, flag = "EVENT_FOUGHT_SUICUNE", requires = "EVENT_GOT_CLEAR_BELL",
    label = "Suicune (Tin Tower 1F, on entry)" },
  { id = "TRAP_VOLTORB", map = "TEAM_ROCKET_BASE_B1F", species = "VOLTORB", level = 23, forced = true,
    escape = false, label = "exploding trap: Voltorb (floor tiles, once each)" },
  { id = "TRAP_GEODUDE", map = "TEAM_ROCKET_BASE_B1F", species = "GEODUDE", level = 21, forced = true,
    escape = false, label = "exploding trap: Geodude (floor tiles, once each)" },
  { id = "TRAP_KOFFING", map = "TEAM_ROCKET_BASE_B1F", species = "KOFFING", level = 21, forced = true,
    escape = false, label = "exploding trap: Koffing (floor tiles, once each)" },
  { id = "SUDOWOODO", map = "ROUTE_36", x = 35, y = 9, species = "SUDOWOODO", level = 20, escape = true,
    flag = "EVENT_FOUGHT_SUDOWOODO", label = "Sudowoodo (SquirtBottle)" },
  { id = "RED_GYARADOS", map = "LAKE_OF_RAGE", x = 18, y = 22, species = "GYARADOS", level = 30, escape = false,
    flag = "EVENT_LAKE_OF_RAGE_RED_GYARADOS", label = "Red Gyarados" },
  { id = "ELECTRODE_1", map = "TEAM_ROCKET_BASE_B2F", x = 7, y = 5, species = "ELECTRODE", level = 23, escape = true,
    flag = "EVENT_TEAM_ROCKET_BASE_B2F_ELECTRODE_1", label = "Electrode 1 (generator)" },
  { id = "ELECTRODE_2", map = "TEAM_ROCKET_BASE_B2F", x = 7, y = 7, species = "ELECTRODE", level = 23, escape = true,
    flag = "EVENT_TEAM_ROCKET_BASE_B2F_ELECTRODE_2", label = "Electrode 2 (generator)" },
  { id = "ELECTRODE_3", map = "TEAM_ROCKET_BASE_B2F", x = 7, y = 9, species = "ELECTRODE", level = 23, escape = true,
    flag = "EVENT_TEAM_ROCKET_BASE_B2F_ELECTRODE_3", label = "Electrode 3 (generator)" },
  { id = "LAPRAS", map = "UNION_CAVE_B2F", x = 11, y = 31, species = "LAPRAS", level = 20, escape = true,
    flag = "EVENT_UNION_CAVE_B2F_LAPRAS", label = "Lapras (Fridays)" },
  { id = "SNORLAX", map = "VERMILION_CITY", x = 34, y = 8, species = "SNORLAX", level = 50, escape = true,
    flag = "EVENT_FOUGHT_SNORLAX", label = "Snorlax (Poke Flute)" },
  { id = "LUGIA", map = "WHIRL_ISLAND_LUGIA_CHAMBER", x = 9, y = 5, species = "LUGIA", level = 60, escape = true,
    flag = "EVENT_FOUGHT_LUGIA", label = "Lugia" },
  { id = "HO_OH", map = "TIN_TOWER_ROOF", x = 9, y = 5, species = "HO_OH", level = 60, escape = true,
    flag = "EVENT_FOUGHT_HO_OH", label = "Ho-Oh" },
}

-- Notes for drivers on the Strength boulder puzzles (logic/manual.lua
-- Manual.boulders). The logic treats every push as possible once the
-- boulder is reached with Strength.
C.boulderNotes = {
  CIANWOOD_GYM = "the boulders at (3..5,7) and (5,1) stand between the door and Chuck; only one push order clears them",
  ICE_PATH_B1F = "each boulder has its own hole (stone table); the boulder at (8,9) is in the way of the hole at (5,12) (playtest)",
  UNION_CAVE_B1F = "the boulder at (7,10) stands between the ladders at (3,3) and (3,11)",
}

-- Objects on ice that are there only some of the time
-- (logic/regions.lua stoppers): a slide stops in front of one while it is
-- there and runs on through its cell while it is not. present = "+NAME"
-- (there while NAME is held) or "-NAME" (there until NAME is held).
C.iceStoppers = {
  -- IcePathB2FMahoganySide.asm: SPRITEMOVEDATA_STILL boulders, hidden until
  -- the matching B1F boulder falls (EVENT_BOULDER_IN_ICE_PATH_<n>A)
  { map = "ICE_PATH_B2F_MAHOGANY_SIDE", x = 11, y = 3, present = "+ICE_PATH_BOULDER_1" },
  { map = "ICE_PATH_B2F_MAHOGANY_SIDE", x = 4, y = 7, present = "+ICE_PATH_BOULDER_2" },
  { map = "ICE_PATH_B2F_MAHOGANY_SIDE", x = 3, y = 12, present = "+ICE_PATH_BOULDER_3" },
  { map = "ICE_PATH_B2F_MAHOGANY_SIDE", x = 12, y = 13, present = "+ICE_PATH_BOULDER_4" },
}

-- People who stand in a one-cell passage until talked to. Talking is always
-- possible from either side, so the logic treats the cell as open; drivers
-- read this list (logic/manual.lua, Manual.talkBlockers) and talk instead of
-- pathing round. `gone` is the object's event flag (set = gone for good).
C.talkBlockers = {
  -- BurnedTowerB1F.asm: ReleaseTheBeasts ends with `appear
  -- BURNEDTOWERB1F_EUSINE` at 10,12, the cell below the only way (10,11)
  -- from the beasts' floor to the ladder. BurnedTowerB1FEusine: he talks,
  -- walks off and `disappear`s, which sets EVENT_EUSINE_IN_BURNED_TOWER.
  -- CianwoodCity.asm sets the same flag when its Suicune scene runs first.
  { id = "burned_tower_eusine", map = "BURNED_TOWER_B1F", x = 10, y = 12, gone = "EVENT_EUSINE_IN_BURNED_TOWER",
    talkFrom = { { x = 10, y = 11, facing = "down" }, { x = 10, y = 13, facing = "up" } },
    label = "Eusine (talk to him; he leaves)" },
}

-- Scene guards (ADR 0010): a scene or coord event that does harm when a
-- shuffled door brings the player to it early. The mod ends the script before
-- its first command until `allow` holds (`flag` equals `is`), so the scene
-- waits and fires later as vanilla would. scene = the map's scene number, or
-- x/y = the coord event's cell.
C.sceneGuards = {
  -- TinTower1F.asm scene 0: a forced Suicune you cannot run from, every entry
  -- until it is beaten or caught (a loss skips `setscene`). Vanilla reaches it
  -- only through the sages, who want the Clear Bell.
  { id = "tin_tower_suicune", map = "TIN_TOWER_1F", scene = 0, flag = "EVENT_GOT_CLEAR_BELL", is = true },
  -- DragonShrine.asm scene 0 starts the quiz on entry with no check on Clair,
  -- and its RISINGBADGE makes Clair skip her battle for good
  -- (BlackthornGym1F.asm: checkflag ENGINE_RISINGBADGE first), so the gramps
  -- never leaves the Dragon's Den door. Wait until Clair is beaten (ADR 0023).
  { id = "dragon_shrine_test", map = "DRAGON_SHRINE", scene = 0, flag = "EVENT_BEAT_CLAIR", is = true },
  -- RadioTower5F.asm coord 0,3 (scene 0) fires with no takeover check: before
  -- the takeover it hands over the Basement Key and arms the boss at 16,5,
  -- whose win clears the tower and gives the Clear Bell. The 7th badge then
  -- starts the takeover again (RadioTowerRocketsScript) with the boss scene
  -- spent, so the Rockets never leave Goldenrod. Wait for the takeover
  -- (InitializeEventsScript sets the flag; the takeover clears it).
  { id = "radio_tower_fake_director", map = "RADIO_TOWER_5F", x = 0, y = 3,
    flag = "EVENT_RADIO_TOWER_ROCKET_TAKEOVER", is = false },
}

-- Scene fixes: one command of a scene that misbehaves when a shuffled door
-- brings the player in from an unexpected side. The mod skips the command
-- when the player stands where `skipAt` says.
C.sceneFixes = {
  -- Route43Gate.asm Route43GateRocketTakeoverScript (scene 0, until the
  -- shakedown is done) picks its branch by VAR_FACING: facing DOWN means
  -- "came in at the top", and RocketScript_Southbound walks the player one
  -- step down (PlayerStepsIn). A shuffled door can land the player on the
  -- bottom warps (4,7)/(5,7) still facing down, and that step leaves the
  -- 10x8 map at (4,8). Skip the step there; the toll and the rest run.
  { id = "route43_gate_step_in", map = "ROUTE_43_GATE", command = "applymovement", object = 0, skipAt = { y = 7 } },
}

-- Forced one-time moves (script warps the player does not choose). The sweep
-- does not use them as travel; logic/strand.lua checks that their landing can
-- walk back to the start.
C.forcedEdges = {
  -- SlowpokeWellB1F.asm TrainerGruntM1: Kurt carries you home after Proton
  { id = "WELL_TO_KURT", from = { map = "SLOWPOKE_WELL_B1F", x = 5, y = 2 }, to = { map = "KURTS_HOUSE", x = 3, y = 3 },
    req = "CLEARED_SLOWPOKE_WELL" },
  -- EcruteakGym.asm EcruteakGymClosed, while the beasts are still in the tower
  { id = "ECRUTEAK_GYM_CLOSED", from = { map = "ECRUTEAK_GYM", x = 3, y = 17 }, to = { map = "ECRUTEAK_CITY", x = 6, y = 27 },
    req = { none = "RELEASED_BEASTS" } },
  -- HallOfFame.asm: after the credits the game resumes at home
  { id = "HALL_OF_FAME_HOME", from = { map = "WILLS_ROOM", x = 5, y = 7 }, to = { map = "PLAYERS_HOUSE_2F", x = 3, y = 3 },
    req = "BEAT_ELITE_FOUR" },
}

return C
