-- Files and folders by their path on disk, through io and the shell rather than LÖVE's filesystem, for what the tool
-- keeps outside the save directory: results, films, the debugger's puzzle queue, a website checkout's pages
local json = require("common.lib.dkjson")
local JsonSafePrecision = require("common.data.JsonSafePrecision")

local diskFiles = {}

-- The whole text of a file, nil when it cannot be opened
---@param path string
---@return string? text
function diskFiles.readFile(path)
  local handle = io.open(path, "rb")
  if not handle then
    return nil
  end
  local text = handle:read("*a")
  handle:close()

  return text
end

-- Writes text as the whole of a file, replacing what it held
---@param path string
---@param text string
---@return boolean written false when the file cannot be opened for writing or the text did not reach it
function diskFiles.writeFile(path, text)
  local handle = io.open(path, "wb")
  if not handle then
    return false
  end
  -- closing flushes what was buffered, so it can fail even after the write succeeded
  local written = handle:write(text)
  local closed = handle:close()

  return written ~= nil and closed ~= nil
end

-- A copy of a value with every number in it rounded to the digits JSON text keeps
---@param value any
---@return any
local function copyWithJSONPrecision(value)
  if type(value) == "table" then
    local copy = {}
    for key, child in pairs(value) do
      copy[key] = copyWithJSONPrecision(child)
    end
    return copy
  end
  -- infinity and NaN can't be rounded, and the encoder writes them as null
  if type(value) == "number" and math.abs(value) < math.huge then
    return JsonSafePrecision.toSafePrecision(value)
  end

  return value
end

-- Writes a table of plain values as the whole of an indented JSON file, its numbers rounded to the digits JSON keeps
---@param path string
---@param value table
---@return boolean written false when the file cannot be written
function diskFiles.writeJSON(path, value)
  return diskFiles.writeFile(path, json.encode(copyWithJSONPrecision(value), {indent = true}))
end

-- Whether a file or folder can be opened at the path
---@param path string? nil for a path that was never given
---@return boolean
function diskFiles.doesFileExist(path)
  local handle = path and io.open(path, "r")
  if not handle then
    return false
  end
  handle:close()

  return true
end

-- Sends what the process prints from now on to the end of a file, in place of where it went before
---@param path string
function diskFiles.sendOutputTo(path)
  local ffi = require("ffi")
  ffi.cdef([[
    void *fopen(const char *path, const char *mode);
    int fclose(void *file);
    int fileno(void *file);
    int dup2(int from, int to);
  ]])
  io.stdout:flush()
  local file = ffi.C.fopen(path, "ab")
  assert(file ~= nil, "cannot write " .. path)
  ffi.C.dup2(ffi.C.fileno(file), 1)
  ffi.C.dup2(ffi.C.fileno(file), 2)
  ffi.C.fclose(file)
end

-- A string as one single-quoted shell argument, each quote inside it closed, escaped and reopened
---@param text string
---@return string
function diskFiles.quoteForShell(text)
  return "'" .. text:gsub("'", "'\\''") .. "'"
end

-- Makes a folder and every folder above it that is missing
---@param path string
function diskFiles.makeDirectory(path)
  os.execute("mkdir -p " .. diskFiles.quoteForShell(path))
end

-- The names of the entries in a folder that match a pattern, sorted; empty when the folder cannot be read. LÖVE's
-- filesystem lists only what is mounted, and these folders are anywhere on disk.
---@param directory string
---@param pattern string? a Lua pattern a name has to match, every name when absent
---@return string[] names
function diskFiles.listFileNames(directory, pattern)
  local names = {}
  local listing = io.popen("ls -1 " .. diskFiles.quoteForShell(directory) .. " 2>/dev/null")
  if not listing then
    return names
  end
  for name in listing:lines() do
    if not pattern or string.match(name, pattern) then
      names[#names + 1] = name
    end
  end
  listing:close()
  table.sort(names)

  return names
end

return diskFiles
