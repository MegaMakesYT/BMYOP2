local component = require("component")
local computer = require("computer")

local hasSerLib, serLib = pcall(require, "serialization")
if not hasSerLib or type(serLib) ~= "table" then
  serLib = nil
end

local hasTermLib, termLib = pcall(require, "term")
if not hasTermLib or type(termLib) ~= "table" then
  termLib = nil
end

local hasUniLib, uniLib = pcall(require, "unicode")
if not hasUniLib or type(uniLib) ~= "table" then
  uniLib = nil
end

local hasFsLib, fsLib = pcall(require, "filesystem")
if not hasFsLib or type(fsLib) ~= "table" then
  fsLib = nil
end

local M = {}
local memoryFiles = {}

local function getMineOsFs()
  if fsLib and type(fsLib.open) == "function" then
    return fsLib
  end
  if type(component) == "table" and type(component.list) == "function" then
    local addr = component.list("filesystem")()
    if addr then
      local ok, proxy = pcall(component.proxy, addr)
      if ok and type(proxy) == "table" and type(proxy.open) == "function" then
        return proxy
      end
    end
  end
  return nil
end

function M.readFileSafe(path)
  if type(io) == "table" and type(io.open) == "function" then
    local ok, f = pcall(io.open, path, "r")
    if ok and f then
      local data = f:read("*a")
      pcall(f.close, f)
      return data
    end
  end

  local fs = getMineOsFs()
  if fs then
    local okOpen, handle = pcall(fs.open, path, "r")
    if okOpen and handle then
      local chunks = {}
      while true do
        local okRead, part = pcall(fs.read, handle, math.huge)
        if not okRead or not part or part == "" then
          break
        end
        table.insert(chunks, part)
      end
      pcall(fs.close, handle)
      return table.concat(chunks)
    end
  end

  return memoryFiles[path]
end

function M.writeFileSafe(path, content, append)
  local txt = tostring(content or "")
  if type(io) == "table" and type(io.open) == "function" then
    local mode = append and "a" or "w"
    local ok, f = pcall(io.open, path, mode)
    if ok and f then
      pcall(f.write, f, txt)
      pcall(f.close, f)
      return true
    end
  end

  local fs = getMineOsFs()
  if fs then
    local mode = append and "a" or "w"
    local okOpen, handle = pcall(fs.open, path, mode)
    if okOpen and handle then
      pcall(fs.write, handle, txt)
      pcall(fs.close, handle)
      return true
    end
  end

  if append then
    memoryFiles[path] = (memoryFiles[path] or "") .. txt
  else
    memoryFiles[path] = txt
  end
  return true
end

function M.readLinesSafe(path)
  local raw = M.readFileSafe(path)
  if type(raw) ~= "string" or raw == "" then
    return {}
  end
  local lines = {}
  for line in raw:gmatch("([^\r\n]*)\r?\n") do
    table.insert(lines, line)
  end
  return lines
end

function M.uSub(str, i, j)
  local s = tostring(str or "")
  if uniLib and type(uniLib.sub) == "function" then
    return uniLib.sub(s, i, j)
  end
  return string.sub(s, i, j)
end

function M.setCursorSafe(x, y)
  if termLib and type(termLib.setCursor) == "function" then
    pcall(termLib.setCursor, x, y)
  end
end

function M.termReadSafe(opts)
  if termLib and type(termLib.read) == "function" then
    local ok, inp = pcall(termLib.read, opts)
    if ok and type(inp) == "string" then
      return inp:gsub("[\r\n]", "")
    end
  end
  return nil
end

local function serializeValue(val, seen)
  local t = type(val)
  if t == "nil" then
    return "nil"
  elseif t == "boolean" then
    return val and "true" or "false"
  elseif t == "number" then
    if val ~= val or val == math.huge or val == -math.huge then
      return "0"
    end
    return tostring(val)
  elseif t == "string" then
    return string.format("%q", val)
  elseif t == "table" then
    seen = seen or {}
    if seen[val] then
      return "nil"
    end
    seen[val] = true

    local parts = {}
    for k, v in pairs(val) do
      local kt = type(k)
      local vt = type(v)
      if (kt == "string" or kt == "number") and (vt == "nil" or vt == "boolean" or vt == "number" or vt == "string" or vt == "table") then
        local keyStr = (kt == "string") and string.format("[%q]", k) or string.format("[%s]", tostring(k))
        local valStr = serializeValue(v, seen)
        table.insert(parts, keyStr .. "=" .. valStr)
      end
    end
    seen[val] = nil
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "nil"
end

function M.encodeState(tbl)
  if serLib and type(serLib.serialize) == "function" then
    local ok, res = pcall(serLib.serialize, tbl)
    if ok and type(res) == "string" then
      return res
    end
  end
  return "return " .. serializeValue(tbl, {})
end

function M.decodeState(raw)
  if type(raw) ~= "string" or raw == "" then
    return false, nil
  end
  if serLib and type(serLib.unserialize) == "function" then
    local ok, res = pcall(serLib.unserialize, raw)
    if ok and type(res) == "table" then
      return true, res
    end
  end
  local chunk, err = load(raw, "=bmz_state", "t", {})
  if not chunk then
    return false, err
  end
  local ok, res = pcall(chunk)
  if not ok or type(res) ~= "table" then
    return false, res
  end
  return true, res
end

function M.safeDate(fmt, fallbackUptime)
  if type(os) == "table" and type(os.date) == "function" then
    local ok, res = pcall(os.date, fmt)
    if ok and res then
      return tostring(res)
    end
  end
  local up = math.floor(computer.uptime() or 0)
  local h = math.floor((up / 3600) % 24)
  local m = math.floor((up / 60) % 60)
  local s = math.floor(up % 60)
  if fallbackUptime then
    return string.format("UP+%02d:%02d:%02d", h, m, s)
  end
  return string.format("%02d:%02d:%02d", h, m, s)
end

return M