-- Preset mod state in an identity's options.lua before a bridge launch.
--
--   luajit tools/bridge/preset.lua <engine_root> <options.lua> <version> <mods> [seed] [scope]
--
--   mods  on | off | keep   enable or disable map_randomizer for <version>
--   seed  integer           mod option `seed` (0 = random); "" or omit to keep
--   scope full | johto      mod option `scope` (ADR 0007); omit to keep
--
-- Why on disk: the engine runs mod entry chunks inside Game:load, before
-- main.lua loads POKEPORT_DRIVER, so the bridge driver is too late to change
-- an option the mod reads at load. The loader reads options.lua's
-- `modOptions[<id>]` and `modsByVersion[<version>][<id>]`
-- (src/mods/Loader.lua Loader:_loadState, src/core/SaveData.lua modEnabled).
-- The file is the engine's restricted Lua-literal format, so it is read and
-- written with the engine's own src/core/SaveSerializer.lua.

local MOD_ID = "map_randomizer"

local root, path, version, mods, seed, scope = arg[1], arg[2], arg[3], arg[4], arg[5], arg[6]
if not (root and path and version and mods) then
  io.stderr:write("usage: preset.lua <engine_root> <options.lua> <version> <on|off|keep> [seed] [scope]\n")
  os.exit(2)
end
package.path = root .. "/?.lua;" .. package.path
local Serializer = require("src.core.SaveSerializer")

local options = {}
local f = io.open(path, "rb")
if f then
  local body = f:read("*a")
  f:close()
  local decoded, err = Serializer.decode(body)
  if type(decoded) ~= "table" then
    io.stderr:write("preset: cannot parse " .. path .. ": " .. tostring(err) .. "\n")
    os.exit(1)
  end
  options = decoded
end

local changed = {}
if mods == "on" or mods == "off" then
  options.modsByVersion = type(options.modsByVersion) == "table" and options.modsByVersion or {}
  local bucket = options.modsByVersion[version]
  if type(bucket) ~= "table" then
    bucket = {}
    options.modsByVersion[version] = bucket
  end
  bucket[MOD_ID] = mods == "on"
  changed[#changed + 1] = ("modsByVersion.%s.%s=%s"):format(version, MOD_ID, tostring(mods == "on"))
elseif mods ~= "keep" then
  io.stderr:write("preset: mods must be on, off or keep\n")
  os.exit(2)
end

if seed and seed ~= "" then
  local n = tonumber(seed)
  if not n or n % 1 ~= 0 or n < 0 then
    io.stderr:write("preset: seed must be a non-negative integer\n")
    os.exit(2)
  end
  options.modOptions = type(options.modOptions) == "table" and options.modOptions or {}
  local bucket = options.modOptions[MOD_ID]
  if type(bucket) ~= "table" then
    bucket = {}
    options.modOptions[MOD_ID] = bucket
  end
  bucket.seed = n
  changed[#changed + 1] = ("modOptions.%s.seed=%d"):format(MOD_ID, n)
end

if scope and scope ~= "" then
  if scope ~= "full" and scope ~= "johto" then
    io.stderr:write("preset: scope must be full or johto\n")
    os.exit(2)
  end
  options.modOptions = type(options.modOptions) == "table" and options.modOptions or {}
  local bucket = options.modOptions[MOD_ID]
  if type(bucket) ~= "table" then
    bucket = {}
    options.modOptions[MOD_ID] = bucket
  end
  bucket.scope = scope
  changed[#changed + 1] = ("modOptions.%s.scope=%s"):format(MOD_ID, scope)
end

if #changed == 0 then
  print("preset: nothing to change")
  os.exit(0)
end

local tmp = path .. ".bridge-tmp"
local out = assert(io.open(tmp, "wb"))
out:write(Serializer.encode(options))
out:close()
local ok, err = os.rename(tmp, path)
if not ok then
  os.remove(tmp)
  io.stderr:write("preset: cannot replace " .. path .. ": " .. tostring(err) .. "\n")
  os.exit(1)
end
print("preset: " .. table.concat(changed, ", "))
