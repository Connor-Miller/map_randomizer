-- The GOALS screen (ADR 0015): two pages, GOALS (the run's progress, the
-- text the GOALS row used to show in the message window) and DOORS (the door
-- log, ui/doorlog.lua). Drawn in the GB frame (160x144) with the engine's own
-- font and box tiles (mod.ui.Font), so it reads like the cart's menus.
--
--   LEFT / RIGHT  switch page
--   UP / DOWN     scroll the door log a line (hold to repeat)
--   A             DOORS: next page of lines (back to the top at the end)
--   B / START     close (back to the start menu)

local Goals = {}
Goals.__index = Goals
Goals.isOpaque = true

local LIST_TOP, LIST_ROWS = 4, 13 -- door lines at rows 4..16
local REPEAT_DELAY, REPEAT_RATE = 16, 3

-- ui: mod.ui; opts = { goals = fn() -> text, doors = fn() -> lines, found, total }
function Goals.new(game, ui, opts)
  local self = setmetatable({}, Goals)
  self.game, self.ui, self.opts = game, ui, opts or {}
  self.page = self.opts.page or "goals"
  self.scroll = 0
  self.held, self.heldFor = nil, 0
  self:refresh()
  return self
end

function Goals:refresh()
  -- the GOALS text is message-window pages (\f) of two lines (\n): here a
  -- page's lines go one under the other, with a blank row between pages
  local ok, text = pcall(self.opts.goals or function() return "" end)
  self.goalLines = {}
  if ok then
    for page in (tostring(text or "") .. "\f"):gmatch("(.-)\f") do
      if #self.goalLines > 0 then self.goalLines[#self.goalLines + 1] = "" end
      for line in (page .. "\n"):gmatch("(.-)\n") do
        if line ~= "" then self.goalLines[#self.goalLines + 1] = line end
      end
    end
  end
  local okD, lines = pcall(self.opts.doors or function() return {} end)
  self.doorLines = okD and lines or {}
end

function Goals:maxScroll()
  return math.max(0, #self.doorLines - LIST_ROWS)
end

function Goals:close()
  local stack = self.game and self.game.stack
  if stack and stack:top() == self then stack:pop() end
end

function Goals:update(_dt)
  local input = self.game and self.game.input
  if not input then return end
  if input:wasPressed("b") or input:wasPressed("start") then
    return self:close()
  end
  if input:wasPressed("left") or input:wasPressed("right") then
    self.page = self.page == "goals" and "doors" or "goals"
    return
  end
  if self.page ~= "doors" then
    if input:wasPressed("a") then self.page = "doors" end
    return
  end
  if input:wasPressed("a") then
    local nextTop = self.scroll + LIST_ROWS
    self.scroll = nextTop > self:maxScroll() and (self.scroll >= self:maxScroll() and 0 or self:maxScroll()) or nextTop
    return
  end
  local dir
  if input:isDown("up") then dir = -1 elseif input:isDown("down") then dir = 1 end
  if not dir then self.held, self.heldFor = nil, 0; return end
  local step = false
  if self.held ~= dir then
    self.held, self.heldFor, step = dir, 0, true
  else
    self.heldFor = self.heldFor + 1
    if self.heldFor >= REPEAT_DELAY and (self.heldFor - REPEAT_DELAY) % REPEAT_RATE == 0 then step = true end
  end
  if step then self.scroll = math.max(0, math.min(self:maxScroll(), self.scroll + dir)) end
end

function Goals:draw()
  local G = love.graphics
  local Font = self.ui and self.ui.Font
  if not (G and Font) then return end
  G.setColor(1, 1, 1, 1)
  G.rectangle("fill", 0, 0, 160, 144)
  Font.drawBox(0, 0, 20, 3)
  Font.drawBox(0, 3, 20, 15)
  G.setColor(0, 0, 0, 1)
  local function print(text, tx, ty) Font.draw(text, tx * 8, ty * 8) end
  local function right(text, txEnd, ty) Font.draw(text, txEnd * 8 - Font.width(text), ty * 8) end
  if self.page == "goals" then
    print("GOALS", 1, 1)
    right("DOORS▶", 19, 1)
    for i, line in ipairs(self.goalLines) do
      if i > LIST_ROWS then break end
      print(line, 1, LIST_TOP + i - 1)
    end
  else
    print("DOORS", 1, 1)
    local o = self.opts
    if o.total and o.total > 0 then right(("%d/%d"):format(o.found or 0, o.total), 19, 1) end
    if #self.doorLines == 0 then
      print("No doors yet.", 1, 5)
      print("Doors you go", 1, 8)
      print("through are", 1, 10)
      print("listed here.", 1, 12)
    end
    for row = 1, LIST_ROWS do
      local line = self.doorLines[self.scroll + row]
      if not line then break end
      if line.header then
        print(line.text, 1, LIST_TOP + row - 1)
      else
        print(line.text, 2, LIST_TOP + row - 1)
      end
    end
    if self.scroll > 0 then print("▲", 18, LIST_TOP) end
    if self.scroll < self:maxScroll() then print("▼", 18, LIST_TOP + LIST_ROWS - 1) end
  end
  G.setColor(1, 1, 1, 1)
end

return Goals
