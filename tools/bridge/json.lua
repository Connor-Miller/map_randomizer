-- Small JSON codec for the bridge's newline-delimited protocol.
--
-- The engine ships src/link/Json.lua, but it has no way to emit `null` from a
-- Lua table (a nil field just vanishes, and the bridge must say `seed: null`),
-- it encodes every empty table as `[]`, and it writes NaN/inf as bare words
-- that no JSON parser accepts. This one is pure Lua, has no engine dependency,
-- and runs under plain luajit for offline tests.
--
--   json.null          sentinel that encodes as null
--   json.object(t)     mark t so an empty t encodes as {} (default is [])
--   json.encode(v)     -> string (never errors: functions/userdata/cycles
--                         encode as strings so a state dump can't crash)
--   json.decode(s)     -> value | nil, err   (null decodes to nil)

local json = {}

json.null = setmetatable({}, { __tostring = function() return "null" end })

local OBJECT = {}
function json.object(t)
  return setmetatable(t or {}, OBJECT)
end

local escapes = {
  ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f",
  ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t",
}

local function encodeString(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return escapes[c] or string.format("\\u%04x", c:byte())
  end) .. '"'
end

local function isArray(t)
  if getmetatable(t) == OBJECT then return false end
  local n = #t
  if n == 0 then return next(t) == nil end
  local count = 0
  for k in pairs(t) do
    if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then return false end
    count = count + 1
  end
  return count == n
end

local encodeValue

local function encodeTable(t, out, seen, depth)
  if seen[t] then out[#out + 1] = '"<cycle>"' return end
  if depth > 32 then out[#out + 1] = '"<depth>"' return end
  seen[t] = true
  if isArray(t) then
    out[#out + 1] = "["
    for i = 1, #t do
      if i > 1 then out[#out + 1] = "," end
      encodeValue(t[i], out, seen, depth + 1)
    end
    out[#out + 1] = "]"
  else
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    out[#out + 1] = "{"
    for i, k in ipairs(keys) do
      if i > 1 then out[#out + 1] = "," end
      out[#out + 1] = encodeString(tostring(k))
      out[#out + 1] = ":"
      encodeValue(t[k], out, seen, depth + 1)
    end
    out[#out + 1] = "}"
  end
  seen[t] = nil
end

encodeValue = function(v, out, seen, depth)
  local t = type(v)
  if v == nil or v == json.null then
    out[#out + 1] = "null"
  elseif t == "boolean" then
    out[#out + 1] = v and "true" or "false"
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then
      out[#out + 1] = "null"
    elseif v % 1 == 0 and v > -2^53 and v < 2^53 then
      out[#out + 1] = string.format("%d", v)
    else
      out[#out + 1] = string.format("%.14g", v)
    end
  elseif t == "string" then
    out[#out + 1] = encodeString(v)
  elseif t == "table" then
    encodeTable(v, out, seen, depth)
  else
    out[#out + 1] = encodeString("<" .. t .. ">")
  end
end

function json.encode(v)
  local out = {}
  encodeValue(v, out, {}, 0)
  return table.concat(out)
end

-- ------------------------------------------------------------------ decode

local decodeValue

local function skip(s, i)
  return s:find("[^ \t\r\n]", i) or #s + 1
end

local function fail(i, what)
  error({ json = true, msg = ("%s at byte %d"):format(what, i) }, 0)
end

local function utf8(code)
  if code < 0x80 then return string.char(code) end
  if code < 0x800 then
    return string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
  end
  return string.char(0xE0 + math.floor(code / 0x1000),
    0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
end

local function decodeString(s, i)
  local out, j = {}, i + 1
  while true do
    local c = s:sub(j, j)
    if c == "" then fail(j, "unterminated string") end
    if c == '"' then return table.concat(out), j + 1 end
    if c == "\\" then
      local e = s:sub(j + 1, j + 1)
      local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t",
                    ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
      if map[e] then
        out[#out + 1] = map[e]
        j = j + 2
      elseif e == "u" then
        local hex = s:sub(j + 2, j + 5)
        if not hex:match("^%x%x%x%x$") then fail(j, "bad \\u escape") end
        out[#out + 1] = utf8(tonumber(hex, 16))
        j = j + 6
      else
        fail(j, "bad escape")
      end
    else
      out[#out + 1] = c
      j = j + 1
    end
  end
end

decodeValue = function(s, i, depth)
  if depth > 64 then fail(i, "too deep") end
  i = skip(s, i)
  local c = s:sub(i, i)
  if c == "{" then
    local t = json.object({})
    i = skip(s, i + 1)
    if s:sub(i, i) == "}" then return t, i + 1 end
    while true do
      i = skip(s, i)
      if s:sub(i, i) ~= '"' then fail(i, "expected key") end
      local k
      k, i = decodeString(s, i)
      i = skip(s, i)
      if s:sub(i, i) ~= ":" then fail(i, "expected ':'") end
      t[k], i = decodeValue(s, i + 1, depth + 1)
      i = skip(s, i)
      local d = s:sub(i, i)
      if d == "}" then return t, i + 1 end
      if d ~= "," then fail(i, "expected ',' or '}'") end
      i = i + 1
    end
  elseif c == "[" then
    local t, n = {}, 0
    i = skip(s, i + 1)
    if s:sub(i, i) == "]" then return t, i + 1 end
    while true do
      n = n + 1
      t[n], i = decodeValue(s, i, depth + 1)
      i = skip(s, i)
      local d = s:sub(i, i)
      if d == "]" then return t, i + 1 end
      if d ~= "," then fail(i, "expected ',' or ']'") end
      i = i + 1
    end
  elseif c == '"' then
    return decodeString(s, i)
  elseif s:sub(i, i + 3) == "true" then
    return true, i + 4
  elseif s:sub(i, i + 4) == "false" then
    return false, i + 5
  elseif s:sub(i, i + 3) == "null" then
    return nil, i + 4
  else
    local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
    if not num or num == "" or num == "-" then fail(i, "unexpected character") end
    local v = tonumber(num)
    if not v then fail(i, "bad number") end
    return v, i + #num
  end
end

function json.decode(s)
  if type(s) ~= "string" then return nil, "not a string" end
  local ok, v, i = pcall(decodeValue, s, 1, 0)
  if not ok then
    return nil, type(v) == "table" and v.msg or tostring(v)
  end
  if skip(s, i) <= #s then return nil, "trailing data at byte " .. i end
  return v
end

return json
