-- Deterministic PRNG for the seed logic: L'Ecuyer's combined multiplicative
-- generator (1988), in exact double arithmetic, so it gives the same stream
-- on LuaJIT, Lua 5.1 and inside the mod sandbox. No bit ops, no math.random.

local Prng = {}
Prng.__index = Prng

local M1, A1 = 2147483563, 40014
local M2, A2 = 2147483399, 40692

-- seed: any non-negative integer below 2^53
function Prng.new(seed)
  seed = math.floor(math.abs(seed or 0))
  local s1 = seed % (M1 - 1) + 1
  local s2 = math.floor(seed / (M1 - 1)) % (M2 - 1) + 1
  local self = setmetatable({ s1 = s1, s2 = s2 }, Prng)
  -- warm up so nearby seeds diverge
  for _ = 1, 8 do self:next() end
  return self
end

-- next integer in [1, 2147483562]
function Prng:next()
  self.s1 = (self.s1 * A1) % M1
  self.s2 = (self.s2 * A2) % M2
  local z = self.s1 - self.s2
  if z < 1 then z = z + (M1 - 1) end
  return z
end

-- integer in [1, n]
function Prng:int(n)
  return (self:next() % n) + 1
end

-- in-place Fisher-Yates
function Prng:shuffle(list)
  for i = #list, 2, -1 do
    local j = self:int(i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

-- The seed tried on attempt `attempt` (0-based) for input `seed`. Attempt 0
-- is the input itself, so a derived seed reproduces its own layout.
function Prng.derive(seed, attempt)
  return (seed + attempt * 2654435761) % 4294967296
end

return Prng
