-- FIELD MOVES: BADGE ONLY (the hm_free option, ADR 0014). With it on, a
-- field move needs the HM in the bag and its badge, not a party Pokemon
-- that knows it: the door shuffle can put the move's obstacle long before a
-- learner can be caught.
--
-- The engine asks one question for every field move it gates on a learner,
-- CheckPartyMove (gen1recomp FieldMoves.partyMoveUser and
-- World:partyMoveUser), through the fieldmove.eligibility hook: facing a
-- tree, a whirlpool, a waterfall, a shore or a boulder (Try*OW). The badge
-- is the engine's own check after it. The party menu lists only the field
-- moves a mon knows (GetMonSubmenuItems), so ui.party.submenu adds the
-- missing ones; the engine's menu path (World:useFieldMove ->
-- FieldMoves.fromMenu) checks the badge itself and takes the move on trust.
--
-- Covered: CUT, FLY, SURF, STRENGTH, FLASH, WHIRLPOOL, WATERFALL (the seven
-- HMs). ROCK SMASH and HEADBUTT are TMs and keep needing a learner.
--
-- The value in play is the save's (exports.hmFree, from its stored layout),
-- not the live option, because the save's layout was proved under it.

local HMS = {
  -- party menu order (FIELD_MOVES in gen1recomp src/ui/gen2/PartyMenu.lua)
  { move = "CUT", item = "HM_CUT", badge = "HIVE" },
  { move = "FLY", item = "HM_FLY", badge = "STORM" },
  { move = "SURF", item = "HM_SURF", badge = "FOG" },
  { move = "STRENGTH", item = "HM_STRENGTH", badge = "PLAIN" },
  { move = "FLASH", item = "HM_FLASH", badge = "ZEPHYR" },
  { move = "WATERFALL", item = "HM_WATERFALL", badge = "RISING" },
  { move = "WHIRLPOOL", item = "HM_WHIRLPOOL", badge = "GLACIER" },
}
local BY_MOVE = {}
for _, hm in ipairs(HMS) do BY_MOVE[hm.move] = hm end
-- wJohtoBadges bit order (gen1recomp FieldMoves.JOHTO_BADGES,
-- constants/engine_flags.asm): MINERAL is bit 4 and STORM bit 5, not the
-- order a vanilla player earns them. A save keyed by position reads FLY's
-- STORMBADGE from bit 5 like the engine does (engine_hook_test).
local JOHTO = { "ZEPHYR", "HIVE", "PLAIN", "FOG", "MINERAL", "STORM", "GLACIER", "RISING" }
-- GetMonSubmenuItems: NUM_MONMENU_ITEMS
local MENU_ROWS = 8

local function holds(save, item)
  local inv = type(save) == "table" and save.inventory
  return type(inv) == "table" and (tonumber(inv[item]) or 0) > 0
end
local function hasBadge(save, badge)
  local owned = type(save) == "table" and save.player and save.player.badges
  if type(owned) ~= "table" then return false end
  if owned[badge] then return true end
  for i, name in ipairs(JOHTO) do if name == badge then return owned[i] == true end end
  return false
end
local function isEgg(mon) return type(mon) == "table" and (mon.isEgg or mon.egg) and true or false end
local function knows(mon, move)
  for _, m in ipairs((type(mon) == "table" and mon.moves) or {}) do
    local id = type(m) == "table" and (m.id or m.move) or m
    if tostring(id):upper():gsub("^MOVE_", "") == move then return true end
  end
  return false
end

return function(mod, exports)
  local function on() return exports.hmFree == true end

  -- facing the obstacle: the first party mon that is not an egg uses it
  -- (its name goes in "<MON> used CUT!"); the engine checks the badge next
  if mod:supports("hooks", "fieldmove.eligibility") then
    mod.hooks:wrap("fieldmove.eligibility", function(next, moveId, ctx)
      local mon = next(moveId, ctx)
      if mon or not on() then return mon end
      local hm = BY_MOVE[tostring(moveId):upper():gsub("^MOVE_", "")]
      local save = ctx and ctx.save
      if not (hm and holds(save, hm.item)) then return mon end
      for _, m in ipairs((ctx and ctx.party) or {}) do
        if not isEgg(m) then return m end
      end
      return mon
    end)
  end

  -- The party menu. GetMonSubmenuItems' box holds eight rows (it grows up
  -- from a fixed bottom; a ninth would leave the screen), so rows are never
  -- squeezed out: each HM held with its badge that the mon does not know is
  -- added before STATS when they all fit with CANCEL kept; otherwise one
  -- FIELD MOVE row is added, and choosing it reopens the same submenu
  -- (PartyMenu:openSubmenu) as a second list: those HMs and CANCEL, at most
  -- 7 + 1 rows. Either way the rows are the engine's own field-move rows
  -- (a `{ move = }` row), used through World:useFieldMove. A mon whose
  -- cart menu is already full (four field moves, no CANCEL) gets no row;
  -- every other party mon's menu has it, and facing the obstacle works.
  local wantList = false
  local function missing(save, mon)
    local add = {}
    for _, hm in ipairs(HMS) do
      if not knows(mon, hm.move) and holds(save, hm.item) and hasBadge(save, hm.badge) then
        add[#add + 1] = { move = hm.move }
      end
    end
    return add
  end
  if mod:supports("hooks", "ui.party.submenu") then
    mod.hooks:wrap("ui.party.submenu", function(next, game, items, mon, ctx)
      items = next(game, items, mon, ctx)
      if not on() or type(items) ~= "table" or (ctx and ctx.battle) or isEgg(mon) then return items end
      local add = missing(game and game.save, mon)
      if #add == 0 then return items end
      local cancel, at
      for i, row in ipairs(items) do
        if row.id == "CANCEL" then cancel = row end
        if not at and row.id == "STATS" then at = i end
      end
      if not cancel then return items end
      if wantList then
        add[#add + 1] = cancel
        return add
      end
      local insert = add
      if #items + #add > MENU_ROWS then
        if #items + 1 > MENU_ROWS then return items end
        insert = { { id = "MAP_RANDOMIZER_FIELD_MOVE", label = "FIELD MOVE", onSelect = function(_, g)
          local top = g and g.stack and g.stack.top and g.stack:top()
          if not (top and top.screenId == "Gen2PartyMenu" and top.openSubmenu) then return end
          wantList = true
          local ok, err = pcall(top.openSubmenu, top)
          wantList = false
          if not ok then mod.log:warn("FIELD MOVE list: %s", tostring(err)) end
        end } }
      end
      at = at or 1
      local out = {}
      for i = 1, at - 1 do out[#out + 1] = items[i] end
      for _, row in ipairs(insert) do out[#out + 1] = row end
      for i = at, #items do out[#out + 1] = items[i] end
      return out
    end)
  end
end
