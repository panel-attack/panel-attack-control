local logger = require("common.lib.logger")

-- Which CPU folder plays each participant: the league's sealed champion, seated as an untracked
-- computerPlayers/<Name><n> folder, or the working copy the debugger was opened with, reloadable without restarting the game
local Champion = {}

Champion.PLAYERS = "common/engine/computerPlayers"
local MODULE_PREFIX = "common.engine.computerPlayers."

---@type string? the folder seated this session, so a track does not compare the files again
local seatedFolder = nil
-- folders of the sealed entries seated this session, by entry
local seatedEntries = {}

-- The league repository, CPU_LEAGUE, which panelAttackControl sets to its own neighbour unless already set
---@return string
function Champion.getLeagueRoot()
  return os.getenv("CPU_LEAGUE") or ""
end

-- The checkout the game runs from, on disk, where seated folders are written
---@return string?
function Champion.findCheckoutRoot()
  return love.filesystem.getRealDirectory(Champion.PLAYERS .. "/computerPlayer.lua")
end

---@param path string
---@return string?
local function readFile(path)
  local file = io.open(path, "rb")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return text
end

---@param path string
---@param text string
local function writeFile(path, text)
  local file = assert(io.open(path, "wb"))
  file:write(text)
  file:close()
end

---@param text string
---@return string
local function quote(text)
  return "'" .. string.gsub(text, "'", "'\\''") .. "'"
end

-- Splits an entry like Modem-36 into its CPU name and the folder it is seated as
---@param entry string
---@return string? name
---@return string? folder
function Champion.splitEntry(entry)
  local name, number = string.match(entry or "", "^(%a+)-(%d+)$")
  if not name then
    return nil, nil
  end
  return name, name .. number
end

-- The league's current champion, read from the league's state.lua; nil when no league is found
---@param leagueRoot string?
---@return {entry: string, folder: string}?
function Champion.findCurrent(leagueRoot)
  local chunk = loadfile((leagueRoot or Champion.getLeagueRoot()) .. "/state.lua")
  if not chunk then
    return nil
  end
  local ok, state = pcall(chunk)
  if not ok or type(state) ~= "table" or type(state.champion) ~= "string" then
    return nil
  end
  local _, folder = Champion.splitEntry(state.champion)
  if not folder then
    return nil
  end
  return {entry = state.champion, folder = folder}
end

-- The folder under an entry's cpu/ that holds its CPU: the one its manifest names, or the entry's name for an entry
-- copied before the league kept the two apart
---@param entryDir string the entry's folder under sealed/
---@param name string the entry's name, e.g. Modem for Modem-36
---@return string
local function readCpuFolder(entryDir, name)
  local chunk = loadfile(entryDir .. "/manifest.lua")
  local ok, manifest = pcall(chunk or error)
  if ok and type(manifest) == "table" and type(manifest.folder) == "string" then
    return manifest.folder
  end
  return name
end

-- Every file of the sealed CPU and the text it is seated with: requires of its own folder pointed at the
-- new one, plus the <folder>.lua shim ComputerPlayer.load looks for
---@param sealedDir string
---@param name string the CPU's own folder name, e.g. Modem or StateBasedCPU
---@param folder string e.g. Modem36
---@return table<string, string> files relative path -> text
function Champion.buildSeatedFiles(sealedDir, name, folder)
  local files = {}
  local own = (MODULE_PREFIX .. name .. "."):gsub("%p", "%%%0")
  local pipe = assert(io.popen("cd " .. quote(sealedDir) .. " && find . -type f"))
  for path in pipe:lines() do
    local relative = string.gsub(path, "^%./", "")
    local text = assert(readFile(sealedDir .. "/" .. relative))
    if string.match(relative, "%.lua$") then
      text = string.gsub(text, own, MODULE_PREFIX .. folder .. ".")
    end
    files[relative] = text
  end
  pipe:close()
  files[folder .. ".lua"] = 'return require("' .. MODULE_PREFIX .. folder .. "." .. name .. '")\n'
  return files
end

-- Whether every file of the seated folder already holds what seating would write
---@param target string
---@param files table<string, string>
---@return boolean
local function isCurrent(target, files)
  for relative, text in pairs(files) do
    if readFile(target .. "/" .. relative) ~= text then
      return false
    end
  end
  return true
end

-- Drops the loaded modules of a CPU folder so the next require reads them from disk
---@param folder string
---@return integer dropped
function Champion.unload(folder)
  local prefix = MODULE_PREFIX .. folder .. "."
  local dropped = 0
  for key in pairs(package.loaded) do
    if key == MODULE_PREFIX .. folder or string.sub(key, 1, #prefix) == prefix then
      package.loaded[key] = nil
      dropped = dropped + 1
    end
  end
  return dropped
end

-- Installs an entry's sealed CPU as computerPlayers/<folder> unless that folder already holds it, the way
-- seatChampion.sh does
---@param entry string e.g. Modem-36
---@param leagueRoot string?
---@param checkoutRoot string?
---@return string folder
---@return boolean changed whether files were written
function Champion.installEntry(entry, leagueRoot, checkoutRoot)
  local name, folder = Champion.splitEntry(entry)
  assert(name and folder, "an entry looks like Modem-36, got " .. tostring(entry))
  local entryDir = (leagueRoot or Champion.getLeagueRoot()) .. "/sealed/" .. entry
  local cpuFolder = readCpuFolder(entryDir, name)
  checkoutRoot = checkoutRoot or assert(Champion.findCheckoutRoot(), "cannot find the checkout on disk")
  local target = checkoutRoot .. "/" .. Champion.PLAYERS .. "/" .. folder
  local files = Champion.buildSeatedFiles(entryDir .. "/cpu/" .. cpuFolder, cpuFolder, folder)
  if isCurrent(target, files) then
    return folder, false
  end

  os.execute("rm -rf " .. quote(target))
  for relative, text in pairs(files) do
    local directory = string.match(target .. "/" .. relative, "^(.*)/[^/]+$")
    os.execute("mkdir -p " .. quote(directory))
    writeFile(target .. "/" .. relative, text)
  end
  Champion.unload(folder)
  logger.info("seated " .. entry .. " as computerPlayers/" .. folder)
  return folder, true
end

-- Installs the champion's sealed CPU as computerPlayers/<folder> when it is not there yet
---@return string? folder nil when there is no champion to seat
function Champion.installChampion()
  if seatedFolder then
    return seatedFolder
  end
  local champion = Champion.findCurrent()
  if not champion then
    return nil
  end
  seatedFolder = Champion.installEntry(champion.entry)
  return seatedFolder
end

-- The ComputerPlayer.load name a participant plays with, nil for one that is not a CPU
---@param participant DebuggerParticipant
---@param entry string? the sealed entry an "entry" participant plays, e.g. Modem-35
---@param working string? the working copy's folder under common/engine/computerPlayers, which a "working" participant needs
---@return string?
function Champion.prepareCpuName(participant, entry, working)
  if participant == "working" then
    return assert(working, "the working copy plays no CPU until the debugger is given --cpu=<a folder under computerPlayers>")
  elseif participant == "champion" then
    return Champion.installChampion()
  elseif participant == "entry" and entry then
    seatedEntries[entry] = seatedEntries[entry] or Champion.installEntry(entry)
    return seatedEntries[entry]
  end
  return nil
end

-- Drops the working copy's modules so the next load reads its Lua from disk again; the champion's
-- folder is a different module path and stays loaded
---@param working string the working copy's folder under common/engine/computerPlayers
---@return integer dropped
function Champion.reloadWorkingCopy(working)
  return Champion.unload(working)
end

return Champion
