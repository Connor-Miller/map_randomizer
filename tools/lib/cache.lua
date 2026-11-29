-- Dev-only: load the imported Crystal cache and make mod/logic requireable.
--
-- The cache root is $CRYSTAL_CACHE, else the crystal-dev identity under
-- LOVE's macOS save directory, else ~/.local/share/love/... on Linux.

local Cache = {}

local function scriptDir()
  local src = debug.getinfo(2, "S").source:sub(2)
  return src:match("^(.*)/[^/]*$") or "."
end

function Cache.setup()
  local here = scriptDir()
  -- tools/lib -> repo root
  local root = here:gsub("/?tools/lib$", "")
  if root == here then root = here .. "/../.." elseif root == "" then root = "." end
  package.path = root .. "/mod/?.lua;" .. root .. "/tools/?.lua;" .. package.path
  return root
end

function Cache.root()
  local env = os.getenv("CRYSTAL_CACHE")
  if env and env ~= "" then return env end
  local home = os.getenv("HOME") or ""
  local mac = home .. "/Library/Application Support/LOVE/crystal-dev/crystal"
  local f = io.open(mac .. "/data/generated/maps.lua", "r")
  if f then f:close(); return mac end
  return home .. "/.local/share/love/crystal-dev/crystal"
end

function Cache.load(name)
  local path = Cache.root() .. "/data/generated/" .. name .. ".lua"
  local chunk, err = loadfile(path)
  if not chunk then
    error(("cannot load %s: %s\nSet CRYSTAL_CACHE to the imported Crystal cache root."):format(path, tostring(err)), 0)
  end
  return chunk()
end

-- the species and encounter tables the seed logic wants beside maps/tilesets
function Cache.worldData()
  return { pokemon = Cache.load("pokemon"), encounters = Cache.load("encounters") }
end

return Cache
